import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/models.dart';
import '../sync/sync_collection.dart';
import '../sync/synced_store.dart';
import 'cloud_sync_repository.dart';

/// Favorites, stored in the same document shape as the native apps
/// (`favoriteToFirestore` on iOS) so all clients can read each other's.
class FavoritesRepository {
  FavoritesRepository(SharedPreferences prefs, this._cloud) : store = SyncedStore(prefs, 'favorites') {
    _migrateLegacy(prefs);
  }

  final CloudSyncRepository _cloud;
  final SyncedStore store;

  /// Newest first.
  List<MovieItem> load() {
    final records = store.records.values.toList()..sort((a, b) => b.date.compareTo(a.date));
    return records.map(_toItem).toList();
  }

  bool contains(String link) => store.contains(link);

  /// Favorited TV shows with their stored episode lists (seasons flattened).
  List<FavoriteShow> shows() => [
        for (final r in store.records.values)
          if (r.data['type'] == 'TV Show' || r.key.contains('/series/'))
            FavoriteShow(
              link: r.key,
              name: (r.data['name'] as String?) ?? '',
              thumbnail: (r.data['thumbnail'] as String?) ?? '',
              episodes: [
                for (final s in (r.data['seasonsList'] as List?) ?? const [])
                  for (final e in ((s as Map)['episodes'] as List?) ?? const [])
                    Episode(
                      number: ((e as Map)['episodeNumber'] as String?) ?? '',
                      name: (e['episodeName'] as String?) ?? '',
                      link: (e['link'] as String?) ?? '',
                    ),
              ],
            ),
      ];

  Future<void> add(MovieDetails d) async {
    // Re-adding must stamp a fresh date so it beats an older deletion.
    final record = SyncedRecord(d.link, DateTime.now(), documentFor(d));
    await store.put(record);
    _cloud.upsert(SyncCollection.favorites, record);
  }

  /// Opening a favorited title refreshes its stored copy from the fresh page
  /// (iOS `refreshFavoriteIfNeeded`): name, poster and the episode list —
  /// otherwise new episodes never reach Continue Watching — plus any field
  /// that's still empty. Local only, and the record keeps its date (that's
  /// its last-writer-wins key, not "last refreshed"). Returns whether it changed.
  Future<bool> refreshIfNeeded(MovieDetails d) async {
    final current = store[d.link];
    if (current == null) return false;
    final fresh = documentFor(d);
    final data = Map<String, Object?>.of(current.data);
    var changed = false;

    void take(String key) {
      final v = fresh[key];
      if (v != null && v != '' && data[key] != v) {
        data[key] = v;
        changed = true;
      }
    }

    take('name');
    take('thumbnail');
    if (d.seasons.isNotEmpty && !_sameEpisodeLinks(data['seasonsList'], fresh['seasonsList'])) {
      data['seasonsList'] = fresh['seasonsList'];
      changed = true;
    }
    for (final key in fresh.keys) {
      if ((data[key] == null || data[key] == '') && fresh[key] != null && fresh[key] != '') {
        data[key] = fresh[key];
        changed = true;
      }
    }
    if (changed) await store.put(SyncedRecord(current.key, current.date, data));
    return changed;
  }

  static bool _sameEpisodeLinks(Object? a, Object? b) {
    List<String> links(Object? seasons) => [
          for (final s in (seasons as List?) ?? const [])
            for (final e in ((s as Map)['episodes'] as List?) ?? const []) ((e as Map)['link'] as String?) ?? '',
        ];
    final la = links(a), lb = links(b);
    if (la.length != lb.length) return false;
    for (var i = 0; i < la.length; i++) {
      if (la[i] != lb[i]) return false;
    }
    return true;
  }

  Future<void> remove(String link) async {
    final at = DateTime.now();
    await store.delete(link, at);
    _cloud.softDelete(SyncCollection.favorites, link, at);
  }

  /// iOS `MoviesDetailsDataModel` fields (minus `addedAt`, which is the record
  /// date). Plain-text cast/genre/… are the joined tag names, as on iOS.
  static Map<String, Object?> documentFor(MovieDetails d) {
    String names(List<TagRef> t) => t.map((e) => e.name).join(', ');
    return {
      'name': d.name,
      'thumbnail': d.thumbnail,
      'linkToWatch': d.link,
      'watchMovieLinkWithEpisodeId': d.link,
      'type': d.type == MediaType.movie ? 'Movie' : 'TV Show',
      'description': d.description,
      'quality': d.quality,
      'cast': names(d.casts),
      'genre': names(d.genres),
      'duration': d.duration,
      'country': names(d.countries),
      'imdb': d.imdb,
      'release': d.release,
      'production': names(d.productions),
      if (d.seasons.isNotEmpty)
        'seasonsList': [
          for (final s in d.seasons)
            {
              'seasonId': s.id,
              'seasonNumber': s.title,
              'episodes': [
                for (final e in s.episodes) {'episodeNumber': e.number, 'episodeName': e.name, 'link': e.link},
              ],
            },
        ],
    };
  }

  static MovieItem _toItem(SyncedRecord r) {
    final d = r.data;
    final release = (d['release'] as String?) ?? '';
    return MovieItem(
      name: (d['name'] as String?) ?? '',
      thumbnail: (d['thumbnail'] as String?) ?? '',
      link: r.key,
      type: d['type'] == 'TV Show' || r.key.contains('/series/') ? MediaType.tvShow : MediaType.movie,
      quality: (d['quality'] as String?) ?? '',
      info: release.length >= 4 ? release.substring(0, 4) : release,
    );
  }

  /// Earlier builds stored a plain JSON list of cards under `favorites`.
  void _migrateLegacy(SharedPreferences prefs) {
    final raw = prefs.getString('favorites');
    if (raw == null) return;
    try {
      final now = DateTime.now();
      for (final e in jsonDecode(raw) as List) {
        final m = MovieItem.fromJson(Map<String, dynamic>.from(e as Map));
        if (store.contains(m.link)) continue;
        store.put(SyncedRecord(m.link, now, {
          'name': m.name,
          'thumbnail': m.thumbnail,
          'type': m.type == MediaType.movie ? 'Movie' : 'TV Show',
          'quality': m.quality,
          'release': m.info,
        }));
      }
    } catch (_) {}
    prefs.remove('favorites');
  }
}

class FavoriteShow {
  final String link;
  final String name;
  final String thumbnail;
  final List<Episode> episodes;
  const FavoriteShow({required this.link, required this.name, required this.thumbnail, required this.episodes});
}
