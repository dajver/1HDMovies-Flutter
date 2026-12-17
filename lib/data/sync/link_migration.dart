import '../../core/site_domain.dart';
import '../repositories/favorites_repository.dart';
import '../repositories/notifications_repository.dart';
import '../repositories/progress_repository.dart';
import '../repositories/watched_repository.dart';
import '../repositories/watched_shows_repository.dart';

/// After a site-domain move, saved records are still keyed by links on the
/// old host, so they stop matching freshly scraped links (favorites look
/// broken, history looks lost). Re-keys everything to the live host — port of
/// iOS `LinkMigration`. Runs at launch and before every sync (cloud records
/// are re-keyed by `CloudSyncRepository.migrateStoredLinks`).
class LinkMigration {
  LinkMigration({
    required this.favorites,
    required this.watched,
    required this.watchedShows,
    required this.progress,
    required this.notifications,
  });

  final FavoritesRepository favorites;
  final WatchedRepository watched;
  final WatchedShowsRepository watchedShows;
  final ProgressRepository progress;
  final NotificationsRepository notifications;

  /// Returns whether anything was re-keyed.
  Future<bool> runLocal() async {
    final live = SiteDomain.live;
    final results = await Future.wait([
      favorites.store.rekey(live, rewriteData: migrateFavoriteData),
      watched.store.rekey(live),
      watchedShows.store.rekey(live),
      progress.store.rekey(live),
      notifications.rekey(live),
    ]);
    return results.any((r) => r);
  }

  /// Links inside a favorite document: watch links and every episode link.
  static Map<String, Object?> migrateFavoriteData(Map<String, Object?> data) {
    final out = Map<String, Object?>.of(data);
    for (final f in const ['linkToWatch', 'watchMovieLinkWithEpisodeId']) {
      if (out[f] is String) out[f] = SiteDomain.live(out[f] as String);
    }
    final seasons = out['seasonsList'];
    if (seasons is List) {
      out['seasonsList'] = [
        for (final s in seasons)
          if (s is Map)
            {
              ...s,
              if (s['episodes'] is List)
                'episodes': [
                  for (final e in s['episodes'] as List)
                    if (e is Map) {...e, if (e['link'] is String) 'link': SiteDomain.live(e['link'] as String)} else e,
                ],
            }
          else
            s,
      ];
    }
    return out;
  }
}
