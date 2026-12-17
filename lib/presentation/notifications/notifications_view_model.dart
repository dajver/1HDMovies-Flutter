import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../domain/notifications.dart';
import '../common/library_notifiers.dart';

class NotificationsState {
  final List<ShowNotification> items;
  final int unreadCount;
  final bool isChecking;
  const NotificationsState({this.items = const [], this.unreadCount = 0, this.isChecking = false});
}

/// New-episode detection (iOS `NewEpisodeService`) + the notifications list.
class NotificationsViewModel extends Notifier<NotificationsState> {
  /// Don't re-check a show more often than this (also limits cloud writes).
  static const recheckInterval = Duration(hours: 6);

  @override
  NotificationsState build() => _read();

  NotificationsState _read({bool isChecking = false}) {
    final repo = ref.read(notificationsRepositoryProvider);
    return NotificationsState(items: repo.notifications(), unreadCount: repo.unreadCount, isChecking: isChecking);
  }

  void reload() => state = _read(isChecking: state.isChecking);

  /// For each favorited show, compares the current episode list with the
  /// last-known snapshot; episodes that appeared since become a notification.
  /// The first time a show is seen only records a baseline (no spam). Shows
  /// checked within [recheckInterval] are skipped unless [force] (pull to refresh).
  Future<void> checkForNewEpisodes({bool force = false}) async {
    if (state.isChecking) return;
    state = _read(isChecking: true);
    final titles = ref.read(titleRepositoryProvider);
    final repo = ref.read(notificationsRepositoryProvider);
    final now = DateTime.now();
    try {
      for (final show in ref.read(favoritesRepositoryProvider).shows()) {
        final snapshot = repo.snapshot(show.link);
        // A favorite saved with an empty name (old parsing) still needs repair.
        final needsRepair = show.name.isEmpty;
        if (!force && !needsRepair && snapshot != null && now.difference(snapshot.lastCheckedAt) < recheckInterval) {
          continue;
        }
        try {
          final details = await titles.details(show.link);
          if (!ref.mounted) return;
          final episodes = [for (final s in details.seasons) ...s.episodes];
          if (episodes.isEmpty) continue;
          // Keep the favorite's stored name / poster / episode list fresh.
          await ref.read(favoritesProvider.notifier).refreshIfNeeded(details);

          if (snapshot != null) {
            final known = snapshot.knownEpisodeLinks.toSet();
            final fresh = episodes.where((e) => !known.contains(e.link)).toList();
            if (fresh.isNotEmpty) {
              await repo.addNewEpisodes(
                showLink: show.link,
                showName: details.name.isNotEmpty ? details.name : show.name,
                showThumbnail: details.thumbnail.isNotEmpty ? details.thumbnail : show.thumbnail,
                newEpisodes: fresh,
                at: now,
              );
              // Marked as watched, but there's more now: everything seen before
              // becomes watched (so Continue Watching lands on the FIRST new
              // episode) and the show returns to active Favorites.
              if (ref.read(watchedShowsProvider).contains(show.link)) {
                await ref.read(watchedProvider.notifier).markAll(snapshot.knownEpisodeLinks);
                await ref.read(watchedShowsProvider.notifier).removeWatched(show.link);
              }
            }
          }
          await repo.saveSnapshot(EpisodeSnapshot(show.link, [for (final e in episodes) e.link], now));
        } catch (e) {
          debugPrint('[notifications] check failed for ${show.name}: $e');
        }
      }
    } finally {
      if (ref.mounted) state = _read();
    }
  }

  Future<void> markAllRead() async {
    await ref.read(notificationsRepositoryProvider).markAllRead();
    reload();
  }
}

final notificationsProvider = NotifierProvider<NotificationsViewModel, NotificationsState>(NotificationsViewModel.new);
