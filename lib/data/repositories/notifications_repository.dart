import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/models.dart';
import '../../domain/notifications.dart';
import 'cloud_sync_repository.dart';

/// Episode snapshots + new-episode notifications (local store; pushes its own
/// writes to the cloud, like the other library repositories).
class NotificationsRepository {
  NotificationsRepository(this._prefs, this._cloud) {
    _load();
  }

  final SharedPreferences _prefs;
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

  Future<void> _save() async {
    await _prefs.setString(_snapshotsKey, jsonEncode(_snapshots.values.map((s) => s.toJson()).toList()));
    await _prefs.setString(_itemsKey, jsonEncode(_notifications.values.map((n) => n.toJson()).toList()));
  }
}
