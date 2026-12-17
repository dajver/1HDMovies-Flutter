import 'package:flutter_test/flutter_test.dart';
import 'package:one_hd_movies/data/providers.dart';
import 'package:one_hd_movies/domain/models.dart';
import 'package:one_hd_movies/presentation/common/library_notifiers.dart';
import 'package:one_hd_movies/presentation/continue_watching/continue_watching_view_model.dart';

import 'fakes.dart';

const showLink = 'https://1hd.one/series/x/';
String ep(int e) => 'https://1hd.one/series/x/1-$e/';

MovieDetails showWith(int episodes, {String name = 'Show', String thumbnail = 'old.jpg'}) => MovieDetails(
      name: name,
      thumbnail: thumbnail,
      link: showLink,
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
          for (var e = 1; e <= episodes; e++) Episode(number: 'Episode $e', name: '', link: ep(e)),
        ]),
      ],
      related: const [],
    );

void main() {
  test('updates name / poster / episodes in place, keeping the record date', () async {
    final c = await makeContainer();
    await c.read(favoritesProvider.notifier).toggle(showWith(2));
    final repo = c.read(favoritesRepositoryProvider);
    final addedAt = repo.store[showLink]!.date;

    expect(await repo.refreshIfNeeded(showWith(2)), isFalse, reason: 'nothing changed');
    expect(await repo.refreshIfNeeded(showWith(3, name: 'Show (2024)', thumbnail: 'new.jpg')), isTrue);

    expect(repo.shows().single.episodes.map((e) => e.link), [ep(1), ep(2), ep(3)]);
    expect(repo.load().single.name, 'Show (2024)');
    expect(repo.load().single.thumbnail, 'new.jpg');
    expect(repo.store[showLink]!.date, addedAt, reason: 'the date is the sync LWW key');
  });

  test('not a favorite → no-op', () async {
    final c = await makeContainer();
    expect(await c.read(favoritesRepositoryProvider).refreshIfNeeded(showWith(3)), isFalse);
    expect(c.read(favoritesProvider), isEmpty);
  });

  test('a caught-up show returns to Continue Watching once a new episode is refreshed in', () async {
    final c = await makeContainer();
    c.listen(continueWatchingProvider, (_, _) {});
    await c.read(favoritesProvider.notifier).toggle(showWith(2));
    await c.read(watchedProvider.notifier).markAll([ep(1), ep(2)]);
    expect(c.read(continueWatchingProvider), isEmpty, reason: 'caught up');

    await c.read(favoritesProvider.notifier).refreshIfNeeded(showWith(3));
    final item = c.read(continueWatchingProvider).single as ShowItem;
    expect(item.episode.link, ep(3));
  });
}
