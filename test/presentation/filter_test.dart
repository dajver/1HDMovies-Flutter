import 'package:flutter_test/flutter_test.dart';
import 'package:one_hd_movies/domain/catalog.dart';
import 'package:one_hd_movies/domain/filter.dart';
import 'package:one_hd_movies/presentation/listing/listing_view_model.dart';

import 'fakes.dart';

void main() {
  test('query uses the site values (type 2 = movies, 1 = series) and skips unset fields', () {
    const f = FilterOptions(genre: 'Drama', year: '2024');
    expect(f.query(movies: true), {'type': '2', 'genre': 'Drama', 'year': '2024', 'sort': 'default'});
    expect(const FilterOptions(sort: FilterSort.lastUpdated).query(movies: false), {
      'type': '1',
      'sort': 'last_updated',
    });
    expect(const FilterOptions().isEmpty, isTrue);
    expect(const FilterOptions(sort: FilterSort.lastUpdated).isEmpty, isFalse);
  });

  test('setting filters restarts pagination on the /filter results; clearing returns to the catalogue', () async {
    const drama = FilterOptions(genre: 'Drama');
    final catalog = FakeCatalog()
      ..pages[ListingSource.movies] = [
        [movie('plain1')],
      ]
      ..filteredPages[(drama, true)] = [
        [movie('d1'), movie('d2')],
        [movie('d3')],
      ];
    final c = await makeContainer(catalog: catalog);
    final p = listingViewModelProvider(ListingSource.movies);
    c.listen(p, (_, _) {});
    await settle();
    expect(c.read(p).items.single.name, 'Title plain1');

    final vm = c.read(p.notifier);
    vm.setFilters(drama);
    await settle();
    expect(c.read(p).items.map((m) => m.name), ['Title d1', 'Title d2']);
    expect(catalog.filteredCalls.single, (drama, true, 1));

    await vm.loadMore();
    expect(c.read(p).items, hasLength(3));

    vm.setFilters(const FilterOptions());
    await settle();
    expect(c.read(p).items.single.name, 'Title plain1');
  });

  test('a filter with no titles is an empty result, not an endless spinner', () async {
    final c = await makeContainer(catalog: FakeCatalog());
    final p = listingViewModelProvider(ListingSource.tvShows);
    c.listen(p, (_, _) {});
    c.read(p.notifier).setFilters(const FilterOptions(country: 'Iceland'));
    await settle();
    expect(c.read(p).isEmptyResult, isTrue);
  });

  test('genre / actor listings have no filter bar', () async {
    final c = await makeContainer(catalog: FakeCatalog());
    final p = listingViewModelProvider(ListingSource.tag(dashboardGenres.first));
    c.listen(p, (_, _) {});
    expect(c.read(p.notifier).supportsFilters, isFalse);
  });
}
