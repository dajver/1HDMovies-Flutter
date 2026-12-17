import 'package:flutter_test/flutter_test.dart';
import 'package:one_hd_movies/data/providers.dart';
import 'package:one_hd_movies/domain/models.dart';
import 'package:one_hd_movies/presentation/common/library_notifiers.dart';
import 'package:one_hd_movies/presentation/details/details_view_model.dart';

import 'fakes.dart';

Season season(int n, int episodes) => Season(
      id: 's$n',
      title: 'Season $n',
      episodes: [
        for (var e = 1; e <= episodes; e++) Episode(number: 'Episode $e', name: '', link: 'https://1hd.one/series/x/$n-$e/'),
      ],
    );

void main() {
  test('favorites toggle updates state and persists', () async {
    final c = await makeContainer();
    final fav = c.read(favoritesProvider.notifier);
    await fav.toggle(movie('a'));
    expect(c.read(isFavoriteProvider(movie('a').link)), isTrue);

    // A fresh read of the repository sees the saved list.
    expect(c.read(favoritesRepositoryProvider).load().single.name, 'Title a');

    await fav.toggle(movie('a'));
    expect(c.read(favoritesProvider), isEmpty);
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
