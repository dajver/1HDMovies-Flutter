import 'package:flutter_test/flutter_test.dart';
import 'package:one_hd_movies/data/providers.dart';
import 'package:one_hd_movies/presentation/common/library_notifiers.dart';

import 'fakes.dart';

String ep(int e) => 'https://1hd.one/series/x/1-$e/';

void main() {
  test('show-level watched moves a favorite from Favorites to Watched and back', () async {
    final c = await makeContainer();
    final d = details('a');
    await c.read(favoritesProvider.notifier).toggle(d);
    expect(c.read(activeFavoritesProvider), hasLength(1));
    expect(c.read(watchedFavoritesProvider), isEmpty);

    await c.read(watchedShowsProvider.notifier).toggle(d.link);
    expect(c.read(isShowWatchedProvider(d.link)), isTrue);
    expect(c.read(activeFavoritesProvider), isEmpty);
    expect(c.read(watchedFavoritesProvider).single.link, d.link);

    await c.read(watchedShowsProvider.notifier).toggle(d.link);
    expect(c.read(activeFavoritesProvider), hasLength(1));
    // Un-watching leaves a tombstone so the removal syncs to other devices.
    expect(c.read(watchedShowsRepositoryProvider).store.tombstones.keys, [d.link]);
  });

  test('marking a season only touches episodes that need changing', () async {
    final c = await makeContainer();
    final watched = c.read(watchedProvider.notifier);
    await watched.markWatched(ep(1));
    final firstMarkedAt = c.read(watchedRepositoryProvider).watchedDates()[ep(1)];

    await watched.markAll([ep(1), ep(2), ep(3)]);
    expect(c.read(watchedProvider), {ep(1), ep(2), ep(3)});
    expect(c.read(watchedRepositoryProvider).watchedDates()[ep(1)], firstMarkedAt,
        reason: 'already-watched episode keeps its original date');

    await watched.unmarkAll([ep(2), ep(3), ep(4)]);
    expect(c.read(watchedProvider), {ep(1)});
    expect(c.read(watchedRepositoryProvider).store.tombstones.keys.toSet(), {ep(2), ep(3)});
  });
}
