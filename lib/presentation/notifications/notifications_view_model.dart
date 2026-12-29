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

class NotificationsViewModel extends Notifier<NotificationsState> {
  static const recheckInterval = Duration(hours: 6);

  @override
  NotificationsState build() => _read();

  NotificationsState _read({bool isChecking = false}) {
    final repo = ref.read(notificationsRepositoryProvider);
    return NotificationsState(items: repo.notifications(), unreadCount: repo.unreadCount, isChecking: isChecking);
  }

  void reload() => state = _read(isChecking: state.isChecking);

  Future<void> checkForNewEpisodes({bool force = false}) async {
    if (state.isChecking) return;
    state = _read(isChecking: true);
    final titles = ref.read(titleRepositoryProvider);
    final repo = ref.read(notificationsRepositoryProvider);
    final now = DateTime.now();
    try {
      for (final show in ref.read(favoritesRepositoryProvider).shows()) {
        final snapshot = repo.snapshot(show.link);
        final needsRepair = show.name.isEmpty;
        if (!force && !needsRepair && snapshot != null && now.difference(snapshot.lastCheckedAt) < recheckInterval) {
          continue;
        }
        try {
          final details = await titles.details(show.link);
          if (!ref.mounted) return;
          final episodes = [for (final s in details.seasons) ...s.episodes];
          if (episodes.isEmpty) continue;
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
