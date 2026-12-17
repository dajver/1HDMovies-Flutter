import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../sync/sync_collection.dart';
import '../sync/synced_store.dart';

/// Cross-device sync with the native apps' Firestore data — a port of the iOS
/// `FirebaseSyncService` rules, which every client must follow identically:
///
/// - every record is keyed by a site URL and carries a date;
/// - a cloud doc is either active or a tombstone (`deleted: true`) — deleting
///   never removes a doc, it soft-deletes it;
/// - both sides reconcile **last-writer-wins by date**, per key.
///
/// Without this, a plain "upload what's missing / download what's missing"
/// union resurrects anything removed on one device from another device's copy.
class CloudSyncRepository {
  CloudSyncRepository({required String? Function() uid, FirebaseFirestore Function()? firestore})
      : _uid = uid, // ignore: prefer_initializing_formals
        _firestore = firestore ?? (() => FirebaseFirestore.instance);

  final String? Function() _uid;
  final FirebaseFirestore Function() _firestore;

  bool get isSignedIn => _uid() != null;

  CollectionReference<Map<String, dynamic>> _col(SyncCollection c, String uid) =>
      _firestore().collection('users').doc(uid).collection(c.path);

  // ------------------------------------------------------------------ codec

  /// Local record → cloud fields (without `deleted` / `updatedAt`).
  static Map<String, Object?> toCloud(SyncCollection c, SyncedRecord r) => switch (c) {
        SyncCollection.favorites => {...r.data, c.keyField: r.key, 'addedAt': Timestamp.fromDate(r.date)},
        SyncCollection.watched ||
        SyncCollection.watchedEpisodes =>
          {c.keyField: r.key, 'watchedAt': Timestamp.fromDate(r.date)},
        SyncCollection.playbackProgress => {...r.data, c.keyField: r.key},
      };

  /// Cloud doc → local record (Timestamps dropped; the date is kept separately).
  static SyncedRecord fromCloud(SyncCollection c, String key, Map<String, dynamic> data, DateTime date) {
    final fields = <String, Object?>{};
    data.forEach((k, v) {
      if (k == 'deleted' || k == 'updatedAt' || k == c.keyField || v is Timestamp) return;
      fields[k] = _jsonSafe(v);
    });
    return SyncedRecord(key, date, fields);
  }

  static Object? _jsonSafe(Object? v) => switch (v) {
        Timestamp t => t.millisecondsSinceEpoch,
        Map m => m.map((k, val) => MapEntry('$k', _jsonSafe(val))),
        List l => l.map(_jsonSafe).toList(),
        _ => v,
      };

  static DateTime cloudDate(SyncCollection c, Map<String, dynamic> data) {
    final ts = data['updatedAt'] ?? data[c.legacyDateField];
    return ts is Timestamp ? ts.toDate() : DateTime.fromMillisecondsSinceEpoch(0);
  }

  static Map<String, Object?> _active(Map<String, Object?> fields, DateTime date) =>
      {...fields, 'deleted': false, 'updatedAt': Timestamp.fromDate(date)};

  static Map<String, Object?> _tombstone(SyncCollection c, String key, DateTime at) =>
      {c.keyField: key, 'deleted': true, 'updatedAt': Timestamp.fromDate(at)};

  // --------------------------------------------- single-record writes (live)

  /// Writes for one record are chained so they land in issue order: each is a
  /// query-then-write, so e.g. a throttled progress upload racing the
  /// "finished" clear could otherwise re-create a doc that was just deleted.
  final Map<String, Future<void>> _chains = {};

  void _enqueue(SyncCollection c, String key, Future<void> Function() op) {
    final chainKey = '${c.path}|$key';
    late final Future<void> next;
    next = (_chains[chainKey] ?? Future<void>.value()).then((_) => op()).catchError((Object e) {
      debugPrint('[sync] ${c.path} write failed: $e');
    }).whenComplete(() {
      if (identical(_chains[chainKey], next)) _chains.remove(chainKey);
    });
    _chains[chainKey] = next;
  }

  /// Waits for in-flight single-record writes (done before a full sync).
  Future<void> drain() => Future.wait(_chains.values.toList());

  QueryDocumentSnapshot<Map<String, dynamic>>? _newest(SyncCollection c, List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) {
    QueryDocumentSnapshot<Map<String, dynamic>>? best;
    for (final d in docs) {
      if (best == null || cloudDate(c, d.data()).isAfter(cloudDate(c, best.data()))) best = d;
    }
    return best;
  }

  /// Upserts one active record, LWW against whatever the cloud holds.
  void upsert(SyncCollection c, SyncedRecord record) {
    final uid = _uid();
    if (uid == null) return;
    _enqueue(c, record.key, () async {
      final col = _col(c, uid);
      final docs = (await col.where(c.keyField, isEqualTo: record.key).get()).docs;
      final payload = _active(toCloud(c, record), record.date);
      final doc = _newest(c, docs);
      if (doc == null) {
        await col.add(payload);
      } else if (!record.date.isBefore(cloudDate(c, doc.data()))) {
        await doc.reference.set(payload);
      }
    });
  }

  /// Soft-deletes one record (writes a tombstone if the cloud never had it).
  void softDelete(SyncCollection c, String key, DateTime at) {
    final uid = _uid();
    if (uid == null) return;
    _enqueue(c, key, () async {
      final col = _col(c, uid);
      final docs = (await col.where(c.keyField, isEqualTo: key).get()).docs;
      final doc = _newest(c, docs);
      if (doc == null) {
        await col.add(_tombstone(c, key, at));
      } else if (!at.isBefore(cloudDate(c, doc.data()))) {
        await doc.reference.update({'deleted': true, 'updatedAt': Timestamp.fromDate(at)});
      }
    });
  }

  // ------------------------------------------------------------- full sync

  /// Reconciles every collection. Returns false when signed out.
  Future<bool> syncAll(Map<SyncCollection, SyncedStore> stores) async {
    final uid = _uid();
    if (uid == null) return false;
    await drain();
    for (final MapEntry(key: c, value: store) in stores.entries) {
      await reconcile(c, store, uid);
    }
    return true;
  }

  /// Last-writer-wins per key:
  /// - local record vs cloud tombstone: newer side wins (delete locally / re-activate cloud);
  /// - local tombstone vs cloud record: likewise (soft-delete cloud / re-insert locally);
  /// - present on one side only: copy it over (tombstones included);
  /// - active on both: progress merges content LWW; the others have nothing to merge.
  @visibleForTesting
  Future<void> reconcile(SyncCollection c, SyncedStore store, String uid) async {
    final col = _col(c, uid);
    final cloud = await _loadCloud(c, col);
    final locals = Map.of(store.records);
    final tombstones = Map.of(store.tombstones);

    for (final MapEntry(:key, value: local) in locals.entries) {
      final entry = cloud[key];
      if (entry == null) {
        await col.add(_active(toCloud(c, local), local.date));
      } else if (!entry.deleted) {
        if (c == SyncCollection.playbackProgress) {
          if (entry.date.isAfter(local.date)) {
            await store.applyRemote(fromCloud(c, key, entry.data, entry.date));
          } else if (local.date.isAfter(entry.date)) {
            await entry.ref.set(_active(toCloud(c, local), local.date));
          }
        }
      } else if (entry.date.isAfter(local.date)) {
        await store.removeLocal(key);
      } else {
        await entry.ref.set(_active(toCloud(c, local), local.date));
      }
    }

    for (final MapEntry(:key, value: deletedAt) in tombstones.entries) {
      if (locals.containsKey(key)) continue; // re-added since; its own date settles it
      final entry = cloud[key];
      if (entry == null) {
        await col.add(_tombstone(c, key, deletedAt));
      } else if (entry.deleted) {
        // Cloud already knows.
      } else if (deletedAt.isAfter(entry.date)) {
        await entry.ref.update({'deleted': true, 'updatedAt': Timestamp.fromDate(deletedAt)});
      } else {
        await store.applyRemote(fromCloud(c, key, entry.data, entry.date));
      }
    }
    // Only the tombstones handled here — a deletion made during the sync stays queued.
    await store.clearTombstones(tombstones);

    for (final MapEntry(:key, value: entry) in cloud.entries) {
      if (!entry.deleted && !locals.containsKey(key) && !tombstones.containsKey(key)) {
        await store.applyRemote(fromCloud(c, key, entry.data, entry.date));
      }
    }
  }

  /// One entry per key. Older builds could leave several docs for one key; the
  /// newest wins and the rest are deleted.
  Future<Map<String, _CloudEntry>> _loadCloud(SyncCollection c, CollectionReference<Map<String, dynamic>> col) async {
    final result = <String, _CloudEntry>{};
    for (final doc in (await col.get()).docs) {
      final data = doc.data();
      final key = data[c.keyField];
      if (key is! String) continue;
      final entry = _CloudEntry(doc.reference, data, cloudDate(c, data), data['deleted'] == true);
      final existing = result[key];
      if (existing == null) {
        result[key] = entry;
      } else if (entry.date.isAfter(existing.date)) {
        await existing.ref.delete();
        result[key] = entry;
      } else {
        await entry.ref.delete();
      }
    }
    return result;
  }
}

class _CloudEntry {
  final DocumentReference<Map<String, dynamic>> ref;
  final Map<String, dynamic> data;
  final DateTime date;
  final bool deleted;
  const _CloudEntry(this.ref, this.data, this.date, this.deleted);
}
