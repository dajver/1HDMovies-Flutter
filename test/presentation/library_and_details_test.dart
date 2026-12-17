import 'package:flutter_test/flutter_test.dart';
import 'package:one_hd_movies/data/providers.dart';
import 'package:one_hd_movies/domain/models.dart';
import 'package:one_hd_movies/presentation/common/library_notifiers.dart';
import 'package:one_hd_movies/presentation/details/details_view_model.dart';

import 'fakes.dart';

MovieDetails details(String id) => MovieDetails(
      name: 'Title $id',
      thumbnail: '',
      link: 'https://1hd.one/movie/$id/',
      type: MediaType.movie,
      description: '',
      quality: 'HD',
      duration: '',
      imdb: '',
      release: '2026-01-01',
      genres: const [TagRef('Drama', '/genre/drama')],
      casts: const [],
      countries: const [],
      productions: const [],
      years: const [],
      seasons: const [],
      related: const [],
    );

Season season(int n, int episodes) => Season(
      id: 's$n',
      title: 'Season $n',
      episodes: [
        for (var e = 1; e <= episodes; e++) Episode(number: 'Episode $e', name: '', link: 'https://1hd.one/series/x/$n-$e/'),
      ],
    );

void main() {
  test('favorites toggle updates state, persists, and leaves a tombstone on removal', () async {
    final c = await makeContainer();
    final fav = c.read(favoritesProvider.notifier);
    final d = details('a');
    await fav.toggle(d);
    expect(c.read(isFavoriteProvider(d.link)), isTrue);
    expect(c.read(favoritesProvider).single.name, 'Title a');

    await fav.toggle(d);
    expect(c.read(favoritesProvider), isEmpty);
    expect(c.read(favoritesRepositoryProvider).store.tombstones.keys, [d.link]);
  });

  group('landing season (iOS currentWatchingSeason)', () {
    final seasons = [season(1, 2), season(2, 2), season(3, 2)];
    String ep(int s, int e) => 'https://1hd.one/series/x/$s-$e/';

    test('nothing watched → first season', () {
      expect(DetailsViewModel.landingSeason(seasons, {}), 0);
    });
    test('furthest-watched season unfinished → that season', () {
      expect(DetailsViewModel.landingSeason(seasons, {ep(1, 1), ep(1, 2), ep(2, 1)}), 1);
    });
    test('furthest-watched season finished → next season', () {
      expect(DetailsViewModel.landingSeason(seasons, {ep(2, 1), ep(2, 2)}), 2);
    });
    test('last season finished → stays on it', () {
      expect(DetailsViewModel.landingSeason(seasons, {ep(3, 1), ep(3, 2)}), 2);
    });
  });
}
