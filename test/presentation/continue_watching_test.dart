import 'package:flutter_test/flutter_test.dart';
import 'package:one_hd_movies/data/providers.dart';
import 'package:one_hd_movies/data/repositories/favorites_repository.dart';
import 'package:one_hd_movies/data/sync/synced_store.dart';
import 'package:one_hd_movies/domain/models.dart';
import 'package:one_hd_movies/presentation/common/library_notifiers.dart';
import 'package:one_hd_movies/presentation/continue_watching/continue_watching_view_model.dart';

import 'fakes.dart';

String ep(int s, int e) => 'https://1hd.one/series/x/$s-$e/';

FavoriteShow show({String link = 'https://1hd.one/series/x/', int seasons = 2, int perSeason = 3}) => FavoriteShow(
      link: link,
      name: 'Show',
      thumbnail: '',
      episodes: [
        for (var s = 1; s <= seasons; s++)
          for (var e = 1; e <= perSeason; e++) Episode(number: 'Episode $e', name: 'S${s}E$e', link: ep(s, e)),
      ],
    );

List<ContinueWatchingItem> build({
  List<FavoriteShow>? shows,
  Set<String> watched = const {},
  Map<String, DateTime> dates = const {},
  Set<String> watchedShows = const {},
  Set<String> resumable = const {},
  List<SyncedRecord> movies = const [],
}) =>
    buildContinueWatching(
      favoriteShows: shows ?? [show()],
      watchedEpisodes: watched,
      watchedDates: dates,
      watchedShows: watchedShows,
      isResumable: resumable.contains,
      inProgressMovies: movies,
    );

void main() {
  group('shows (iOS ContinueWatchingViewModel rules)', () {
    test('not started → not in the row', () {
      expect(build(), isEmpty);
    });

    test('proposes the episode after the FURTHEST watched one, even if earlier ones were skipped', () {
      final item = build(watched: {ep(1, 1), ep(2, 1)}).single as ShowItem;
      expect(item.episode.link, ep(2, 2));
      expect(item.isResume, isFalse);
      expect(item.remaining, 2);
    });

    test('furthest episode abandoned mid-way → resume it instead of advancing', () {
      final item = build(watched: {ep(1, 2)}, resumable: {ep(1, 2)}).single as ShowItem;
      expect(item.episode.link, ep(1, 2));
      expect(item.isResume, isTrue);
    });

    test('next episode already started → "Resume" it', () {
      final item = build(watched: {ep(1, 1)}, resumable: {ep(1, 2)}).single as ShowItem;
      expect(item.episode.link, ep(1, 2));
      expect(item.isResume, isTrue);
    });

    test('caught up → drops out', () {
      expect(build(watched: {ep(2, 3)}), isEmpty);
    });

    test('show-level watched → excluded', () {
      expect(build(watched: {ep(1, 1)}, watchedShows: {show().link}), isEmpty);
    });
  });

  test('movies in progress are included, everything ordered by last watched', () {
    final items = build(
      watched: {ep(1, 1)},
      dates: {ep(1, 1): DateTime(2026, 1, 2)},
      movies: [
        SyncedRecord('https://1hd.one/movie/m/', DateTime(2026, 1, 3), {'title': 'Movie M'}),
        SyncedRecord('https://1hd.one/movie/old/', DateTime(2026, 1, 1), {'title': 'Old'}),
      ],
    );
    expect(items.map((i) => i.title), ['Movie M', 'Show', 'Old']);
    expect(items.first, isA<MovieItemInProgress>());
  });

  group('view model with real repositories', () {
    MovieDetails favoriteShow() => MovieDetails(
          name: 'Show',
          thumbnail: 'poster.jpg',
          link: 'https://1hd.one/series/x/',
          type: MediaType.tvShow,
          description: '',
          quality: '',
          duration: '',
          imdb: '',
          release: '',
          genres: const [],
          casts: const [],
          countries: const [],
          productions: const [],
          years: const [],
          seasons: [
            Season(id: 's1', title: 'Season 1', episodes: [
              for (var e = 1; e <= 3; e++) Episode(number: 'Episode $e', name: '', link: ep(1, e)),
            ]),
          ],
          related: const [],
        );

    test('watching an episode surfaces the show; Remove marks it show-level watched', () async {
      final c = await makeContainer();
      c.listen(continueWatchingProvider, (_, _) {});
      await c.read(favoritesProvider.notifier).toggle(favoriteShow());
      expect(c.read(continueWatchingProvider), isEmpty);

      await c.read(watchedProvider.notifier).markWatched(ep(1, 1));
      final item = c.read(continueWatchingProvider).single as ShowItem;
      expect(item.episode.link, ep(1, 2));
      expect(item.thumbnail, 'poster.jpg');

      await c.read(continueWatchingProvider.notifier).remove(item);
      expect(c.read(watchedShowsProvider), contains('https://1hd.one/series/x/'));
      expect(c.read(continueWatchingProvider), isEmpty);
    });

    test('a movie resume point appears live and leaves when removed', () async {
      final c = await makeContainer();
      c.listen(continueWatchingProvider, (_, _) {});
      const url = 'https://1hd.one/movie/m/';
      await c.read(progressRepositoryProvider).save(url, const Duration(minutes: 20), const Duration(minutes: 100),
          title: 'Movie M', contentType: 'Movie');
      await settle(); // change stream → recompute
      final item = c.read(continueWatchingProvider).single;
      expect(item.title, 'Movie M');

      await c.read(continueWatchingProvider.notifier).remove(item);
      await settle();
      expect(c.read(continueWatchingProvider), isEmpty);
      expect(c.read(progressRepositoryProvider).position(url), isNull);
    });

    test('past 85% the movie counts as finished', () async {
      final c = await makeContainer();
      c.listen(continueWatchingProvider, (_, _) {});
      await c.read(progressRepositoryProvider).save('https://1hd.one/movie/m/', const Duration(minutes: 90),
          const Duration(minutes: 100), title: 'M', contentType: 'Movie');
      await settle();
      expect(c.read(continueWatchingProvider), isEmpty);
    });
  });
}
