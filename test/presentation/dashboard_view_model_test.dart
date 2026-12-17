import 'package:flutter_test/flutter_test.dart';
import 'package:one_hd_movies/domain/catalog.dart';
import 'package:one_hd_movies/domain/models.dart';
import 'package:one_hd_movies/presentation/dashboard/dashboard_view_model.dart';

import 'fakes.dart';

void main() {
  test('splits home rows into Top Movies / Top TV Shows, de-duplicated', () async {
    final catalog = FakeCatalog()
      ..homeContent = HomeContent(featured: const [], sections: [
        ('Latest Movies', [movie('a'), movie('b')]),
        ('Latest TV Series', [movie('s', type: MediaType.tvShow)]),
        ('Top Rated', [movie('a')]), // duplicate of a row above
      ])
      ..pages[ListingSource.movies] = [
        [movie('m1')],
      ];
    final c = await makeContainer(catalog: catalog);
    c.read(dashboardViewModelProvider);
    await settle();

    final s = c.read(dashboardViewModelProvider);
    expect(s.homeLoading, isFalse);
    expect(s.topMovies.map((m) => m.name), ['Title a', 'Title b']);
    expect(s.topTvShows.map((m) => m.name), ['Title s']);
    expect(s.movies.single.name, 'Title m1');
  });

  test('one broken genre page does not blank the others', () async {
    final catalog = FakeCatalog()..failing.add(ListingSource.tag(dashboardGenres.first));
    for (final g in dashboardGenres.skip(1)) {
      catalog.pages[ListingSource.tag(g)] = [
        [movie(g.name)],
      ];
    }
    final c = await makeContainer(catalog: catalog);
    c.read(dashboardViewModelProvider);
    await settle();

    final rows = c.read(dashboardViewModelProvider).genreRows;
    expect(rows.containsKey(dashboardGenres.first.name), isFalse);
    expect(rows, hasLength(dashboardGenres.length - 1));
  });

  test('offline only when the home page failed and nothing else loaded', () async {
    final c = await makeContainer(catalog: FakeCatalog()..failHome = true);
    c.read(dashboardViewModelProvider);
    await settle();
    expect(c.read(dashboardViewModelProvider).isOffline, isTrue);
  });
}
