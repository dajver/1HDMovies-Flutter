import 'package:flutter_test/flutter_test.dart';
import 'package:one_hd_movies/domain/catalog.dart';
import 'package:one_hd_movies/domain/models.dart';
import 'package:one_hd_movies/presentation/dashboard/dashboard_view_model.dart';

import 'fakes.dart';

void main() {
  test('home page feeds the carousel and New Releases; catalogues feed Movies / TV Shows', () async {
    final catalog = FakeCatalog()
      ..homeContent = const HomeContent(
        featured: [
          FeaturedItem(
            name: 'Hero',
            backdrop: 'b.jpg',
            link: 'https://1hd.one/movie/hero/',
            info: 'HD · Movie · 2026',
            description: '',
          ),
        ],
        sections: [],
      )
      ..pages[ListingSource.movies] = [
        [movie('m1')],
      ]
      ..pages[ListingSource.tvShows] = [
        [movie('s1', type: MediaType.tvShow)],
      ];
    final c = await makeContainer(catalog: catalog);
    c.read(dashboardViewModelProvider);
    await settle();

    final s = c.read(dashboardViewModelProvider);
    expect(s.homeLoading, isFalse);
    expect(s.featured.single.name, 'Hero');
    expect(s.newReleases.single.quality, 'HD');
    expect(s.movies.single.name, 'Title m1');
    expect(s.tvShows.single.name, 'Title s1');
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
