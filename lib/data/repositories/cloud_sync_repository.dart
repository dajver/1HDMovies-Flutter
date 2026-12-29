import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

import '../../core/site_domain.dart';

import '../../domain/notifications.dart';
import '../sync/sync_collection.dart';
import '../sync/synced_store.dart';
import 'notifications_repository.dart';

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
    SyncCollection.watchedEpisodes => {c.keyField: r.key, 'watchedAt': Timestamp.fromDate(r.date)},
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

  static Map<String, Object?> _active(Map<String, Object?> fields, DateTime date) => {
    ...fields,
    'deleted': false,
    'updatedAt': Timestamp.fromDate(date),
  };

  static Map<String, Object?> _tombstone(SyncCollection c, String key, DateTime at) => {
    c.keyField: key,
    'deleted': true,
    'updatedAt': Timestamp.fromDate(at),
  };

  // --------------------------------------------- single-record writes (live)

  /// Writes for one record are chained so they land in issue order: each is a
  /// query-then-write, so e.g. a throttled progress upload racing the
  /// "finished" clear could otherwise re-create a doc that was just deleted.
  final Map<String, Future<void>> _chains = {};

  void _enqueue(SyncCollection c, String key, Future<void> Function() op) => _enqueueNamed(c.path, key, op);

  /// Waits for in-flight single-record writes (done before a full sync).
  Future<void> drain() => Future.wait(_chains.values.toList());

  QueryDocumentSnapshot<Map<String, dynamic>>? _newest(
    SyncCollection c,
    List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
  ) {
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
  Future<void> reconcile(SyncCollection c, SyncedStore store, String uid) =>
      // One local write for the whole pass (see BatchedPrefsWrites).
      store.batch(() => _reconcile(c, store, uid));

  Future<void> _reconcile(SyncCollection c, SyncedStore store, String uid) async {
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
  // ---------------------------------------------- domain-move link migration

  /// Re-keys site links stored in cloud docs to the live host, with field
  /// updates in place (iOS `migrateStoredLinks`). Must run before reconciling:
  /// records are matched by link, so old-host docs would otherwise be
  /// duplicated. If a doc already exists under the live-host key it was
  /// written after the move, so the old-host doc is dropped.
  Future<void> migrateStoredLinks() async {
    final uid = _uid();
    if (uid == null) return;
    Map<String, Object?> moved(Map<String, dynamic> d, List<String> fields) => {
      for (final f in fields)
        if (d[f] is String && SiteDomain.live(d[f] as String) != d[f]) f: SiteDomain.live(d[f] as String),
    };

    await _migrateCollection(uid, 'favorites', 'linkToDetails', (d) {
      final updates = moved(d, const ['linkToDetails', 'linkToWatch', 'watchMovieLinkWithEpisodeId']);
      final seasons = d['seasonsList'];
      if (seasons is List) {
        final migrated = [
          for (final s in seasons)
            if (s is Map)
              {
                ...s,
                if (s['episodes'] is List)
                  'episodes': [
                    for (final e in s['episodes'] as List)
                      if (e is Map && e['link'] is String) {...e, 'link': SiteDomain.live(e['link'] as String)} else e,
                  ],
              }
            else
              s,
        ];
        if (jsonEncode(migrated) != jsonEncode(seasons)) updates['seasonsList'] = migrated;
      }
      return updates;
    });
    await _migrateCollection(uid, 'watched', 'linkToDetails', (d) => moved(d, const ['linkToDetails']));
    await _migrateCollection(uid, 'watchedEpisodes', 'episodeLink', (d) => moved(d, const ['episodeLink']));
    await _migrateCollection(uid, 'playbackProgress', 'contentLink', (d) => moved(d, const ['contentLink']));
    await _migrateCollection(uid, _snapshots, 'linkToDetails', (d) {
      final updates = moved(d, const ['linkToDetails']);
      final links = d['knownEpisodeLinks'];
      if (links is List) {
        final live = [for (final l in links) l is String ? SiteDomain.live(l) : l];
        if (!listEquals(live, links)) updates['knownEpisodeLinks'] = live;
      }
      return updates;
    });
    await _migrateCollection(uid, _notifications, 'showLinkToDetails', (d) => moved(d, const ['showLinkToDetails']));
  }

  Future<void> _migrateCollection(
    String uid,
    String name,
    String keyField,
    Map<String, Object?> Function(Map<String, dynamic>) rewrite,
  ) async {
    try {
      final docs = (await _named(uid, name).get()).docs;
      final keys = {
        for (final d in docs)
          if (d.data()[keyField] is String) d.data()[keyField] as String,
      };
      for (final doc in docs) {
        final data = doc.data();
        final updates = rewrite(data);
        if (updates.isEmpty) continue;
        final oldKey = data[keyField], newKey = updates[keyField];
        if (oldKey is String && newKey is String) {
          keys.remove(oldKey);
          if (keys.contains(newKey)) {
            await doc.reference.delete();
            continue;
          }
          keys.add(newKey);
        }
        await doc.reference.update(updates);
      }
    } catch (e) {
      debugPrint('[sync] link migration failed for $name: $e');
    }
  }

  // ------------------------------------- episode snapshots & notifications
  //
  // Never deleted. Snapshots: newest `lastCheckedAt` wins. Notifications: newest
  // `detectedAt` wins; on the same batch a "read" propagates (iOS rules).

  static const _snapshots = 'episodeSnapshots';
  static const _notifications = 'showNotifications';

  CollectionReference<Map<String, dynamic>> _named(String uid, String name) =>
      _firestore().collection('users').doc(uid).collection(name);

  static DateTime _ts(Object? v) => v is Timestamp ? v.toDate() : DateTime.fromMillisecondsSinceEpoch(0);

  static Map<String, Object> _snapshotData(EpisodeSnapshot s) => {
    'linkToDetails': s.showLink,
    'knownEpisodeLinks': s.knownEpisodeLinks,
    'lastCheckedAt': Timestamp.fromDate(s.lastCheckedAt),
  };

  static Map<String, Object> _notificationData(ShowNotification n) => {
    'showLinkToDetails': n.showLink,
    'showName': n.showName,
    'showThumbnail': n.showThumbnail,
    'newEpisodeCount': n.newEpisodeCount,
    'latestEpisodeNumber': n.latestEpisodeNumber,
    'latestEpisodeName': n.latestEpisodeName,
    'detectedAt': Timestamp.fromDate(n.detectedAt),
    'isRead': n.isRead,
  };

  void uploadSnapshot(EpisodeSnapshot s) {
    final uid = _uid();
    if (uid == null) return;
    _enqueueNamed(_snapshots, s.showLink, () => _uploadSnapshot(uid, s));
  }

  Future<void> _uploadSnapshot(String uid, EpisodeSnapshot s) async {
    final col = _named(uid, _snapshots);
    final docs = (await col.where('linkToDetails', isEqualTo: s.showLink).get()).docs;
    if (docs.isEmpty) {
      await col.add(_snapshotData(s));
    } else if (s.lastCheckedAt.isAfter(_ts(docs.first.data()['lastCheckedAt']))) {
      await docs.first.reference.set(_snapshotData(s));
    }
  }

  void uploadNotification(ShowNotification n) {
    final uid = _uid();
    if (uid == null) return;
    _enqueueNamed(_notifications, n.showLink, () => _uploadNotification(uid, n));
  }

  Future<void> _uploadNotification(String uid, ShowNotification n) async {
    final col = _named(uid, _notifications);
    final docs = (await col.where('showLinkToDetails', isEqualTo: n.showLink).get()).docs;
    if (docs.isEmpty) {
      await col.add(_notificationData(n));
      return;
    }
    final cloud = docs.first.data();
    final cloudDate = _ts(cloud['detectedAt']);
    if (n.detectedAt.isAfter(cloudDate)) {
      await docs.first.reference.set(_notificationData(n));
    } else if (n.detectedAt == cloudDate && n.isRead && cloud['isRead'] != true) {
      await docs.first.reference.update({'isRead': true});
    }
  }

  void markNotificationsRead(List<String> showLinks) {
    final uid = _uid();
    if (uid == null || showLinks.isEmpty) return;
    final links = showLinks.toSet();
    _enqueueNamed(_notifications, '*read*', () async {
      for (final doc in (await _named(uid, _notifications).get()).docs) {
        if (links.contains(doc.data()['showLinkToDetails']) && doc.data()['isRead'] != true) {
          await doc.reference.update({'isRead': true});
        }
      }
    });
  }

  /// Full pass: push every local snapshot / notification, then pull newer ones.
  Future<void> syncNotifications(NotificationsRepository repo) async {
    final uid = _uid();
    if (uid == null) return;
    await repo.batch(() => _syncNotifications(repo, uid));
  }

  Future<void> _syncNotifications(NotificationsRepository repo, String uid) async {
    for (final s in repo.snapshots.toList()) {
      await _uploadSnapshot(uid, s);
    }
    for (final doc in (await _named(uid, _snapshots).get()).docs) {
      final d = doc.data();
      final link = d['linkToDetails'];
      if (link is! String) continue;
      final remote = EpisodeSnapshot(
        link,
        List<String>.from(d['knownEpisodeLinks'] as List? ?? const []),
        _ts(d['lastCheckedAt']),
      );
      final local = repo.snapshot(link);
      if (local == null || remote.lastCheckedAt.isAfter(local.lastCheckedAt)) await repo.applyRemoteSnapshot(remote);
    }

    for (final n in repo.allNotifications.toList()) {
      await _uploadNotification(uid, n);
    }
    for (final doc in (await _named(uid, _notifications).get()).docs) {
      final d = doc.data();
      final link = d['showLinkToDetails'];
      if (link is! String) continue;
      final remote = ShowNotification(
        showLink: link,
        showName: d['showName'] as String? ?? '',
        showThumbnail: d['showThumbnail'] as String? ?? '',
        newEpisodeCount: (d['newEpisodeCount'] as num?)?.toInt() ?? 0,
        latestEpisodeNumber: d['latestEpisodeNumber'] as String? ?? '',
        latestEpisodeName: d['latestEpisodeName'] as String? ?? '',
        detectedAt: _ts(d['detectedAt']),
        isRead: d['isRead'] == true,
      );
      final local = repo.notification(link);
      if (local == null || remote.detectedAt.isAfter(local.detectedAt)) {
        await repo.applyRemoteNotification(remote);
      } else if (remote.detectedAt == local.detectedAt && remote.isRead && !local.isRead) {
        await repo.applyRemoteNotification(local.copyWith(isRead: true));
      }
    }
  }

  void _enqueueNamed(String collection, String key, Future<void> Function() op) {
    final chainKey = '$collection|$key';
    late final Future<void> next;
    next = (_chains[chainKey] ?? Future<void>.value())
        .then((_) => op())
        .catchError((Object e) {
          debugPrint('[sync] $collection write failed: $e');
        })
        .whenComplete(() {
          if (identical(_chains[chainKey], next)) _chains.remove(chainKey);
        });
    _chains[chainKey] = next;
  }
}

class _CloudEntry {
  final DocumentReference<Map<String, dynamic>> ref;
  final Map<String, dynamic> data;
  final DateTime date;
  final bool deleted;
  const _CloudEntry(this.ref, this.data, this.date, this.deleted);
}
