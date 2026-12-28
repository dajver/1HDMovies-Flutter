import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/models.dart';
import '../../domain/notifications.dart';
import '../sync/batched_prefs_writes.dart';
import 'cloud_sync_repository.dart';

/// Episode snapshots + new-episode notifications (local store; pushes its own
/// writes to the cloud, like the other library repositories).
class NotificationsRepository with BatchedPrefsWrites {
  NotificationsRepository(this._prefs, this._cloud) {
    _load();
  }

  final SharedPreferences _prefs;

  @override
  SharedPreferences get prefs => _prefs;
  final CloudSyncRepository _cloud;
  final Map<String, EpisodeSnapshot> _snapshots = {};
  final Map<String, ShowNotification> _notifications = {};

  static const _snapshotsKey = 'notifications.snapshots';
  static const _itemsKey = 'notifications.items';

  EpisodeSnapshot? snapshot(String showLink) => _snapshots[showLink];
  Iterable<EpisodeSnapshot> get snapshots => _snapshots.values;

  /// Newest first.
  List<ShowNotification> notifications() =>
      _notifications.values.toList()..sort((a, b) => b.detectedAt.compareTo(a.detectedAt));

  int get unreadCount => _notifications.values.where((n) => !n.isRead).length;

  Future<void> saveSnapshot(EpisodeSnapshot s) async {
    _snapshots[s.showLink] = s;
    await _save();
    _cloud.uploadSnapshot(s);
  }

  /// One notification per show: while unread the count accumulates; a batch
  /// after the user has read it starts a fresh count (iOS `upsertNotification`).
  Future<void> addNewEpisodes({
    required String showLink,
    required String showName,
    required String showThumbnail,
    required List<Episode> newEpisodes,
    required DateTime at,
  }) async {
    if (newEpisodes.isEmpty) return;
    final existing = _notifications[showLink];
    final latest = newEpisodes.last;
    final n = ShowNotification(
      showLink: showLink,
      showName: existing?.showName.isNotEmpty == true && showName.isEmpty ? existing!.showName : showName,
      showThumbnail: showThumbnail.isNotEmpty ? showThumbnail : (existing?.showThumbnail ?? ''),
      newEpisodeCount: existing == null || existing.isRead
          ? newEpisodes.length
          : existing.newEpisodeCount + newEpisodes.length,
      latestEpisodeNumber: latest.number,
      latestEpisodeName: latest.name,
      detectedAt: at,
      isRead: false,
    );
    _notifications[showLink] = n;
    await _save();
    _cloud.uploadNotification(n);
  }

  Future<void> markAllRead() async {
    final unread = _notifications.values.where((n) => !n.isRead).map((n) => n.showLink).toList();
    if (unread.isEmpty) return;
    for (final link in unread) {
      _notifications[link] = _notifications[link]!.copyWith(isRead: true);
    }
    await _save();
    _cloud.markNotificationsRead(unread);
  }

  /// Re-keys snapshots / notifications after a site-domain move (newer copy
  /// already under the live host wins). Returns whether anything changed.
  Future<bool> rekey(String Function(String) rewrite) async {
    var changed = false;
    for (final old in _snapshots.keys.toList()) {
      final s = _snapshots[old]!;
      final key = rewrite(old);
      final known = s.knownEpisodeLinks.map(rewrite).toList();
      if (key == old && listEquals(known, s.knownEpisodeLinks)) continue;
      changed = true;
      _snapshots.remove(old);
      if (key != old && _snapshots.containsKey(key)) continue;
      _snapshots[key] = EpisodeSnapshot(key, known, s.lastCheckedAt);
    }
    for (final old in _notifications.keys.toList()) {
      final key = rewrite(old);
      if (key == old) continue;
      changed = true;
      final n = _notifications.remove(old)!;
      if (_notifications.containsKey(key)) continue;
      _notifications[key] = ShowNotification(
        showLink: key,
        showName: n.showName,
        showThumbnail: n.showThumbnail,
        newEpisodeCount: n.newEpisodeCount,
        latestEpisodeNumber: n.latestEpisodeNumber,
        latestEpisodeName: n.latestEpisodeName,
        detectedAt: n.detectedAt,
        isRead: n.isRead,
      );
    }
    if (changed) await _save();
    return changed;
  }

  // ---- used by the sync engine ----

  Future<void> applyRemoteSnapshot(EpisodeSnapshot s) async {
    _snapshots[s.showLink] = s;
    await _save();
  }

  Future<void> applyRemoteNotification(ShowNotification n) async {
    _notifications[n.showLink] = n;
    await _save();
  }

  ShowNotification? notification(String showLink) => _notifications[showLink];
  Iterable<ShowNotification> get allNotifications => _notifications.values;

  void _load() {
    try {
      for (final e in jsonDecode(_prefs.getString(_snapshotsKey) ?? '[]') as List) {
        final s = EpisodeSnapshot.fromJson(Map<String, dynamic>.from(e as Map));
        _snapshots[s.showLink] = s;
      }
      for (final e in jsonDecode(_prefs.getString(_itemsKey) ?? '[]') as List) {
        final n = ShowNotification.fromJson(Map<String, dynamic>.from(e as Map));
        _notifications[n.showLink] = n;
      }
    } catch (_) {
      _snapshots.clear();
      _notifications.clear();
    }
  }

  Future<void> _save() => persist();

  @override
  Future<void> writeAll() async {
    await writeString(_snapshotsKey, jsonEncode(_snapshots.values.map((s) => s.toJson()).toList()));
    await writeString(_itemsKey, jsonEncode(_notifications.values.map((n) => n.toJson()).toList()));
  }
}
