import 'package:flutter_test/flutter_test.dart';
import 'package:one_hd_movies/domain/catalog.dart';
import 'package:one_hd_movies/presentation/listing/listing_view_model.dart';

import 'fakes.dart';

void main() {
  test('appends pages and stops when the site repeats the last page', () async {
    final catalog = FakeCatalog()
      ..pages[ListingSource.movies] = [
        [movie('1'), movie('2')],
        [movie('3')],
      ];
    final c = await makeContainer(catalog: catalog);
    final provider = listingViewModelProvider(ListingSource.movies);
    c.listen(provider, (_, _) {}); // keep the autoDispose provider alive
    await settle();

    final vm = c.read(provider.notifier);
    await vm.loadMore(); // page 2
    await vm.loadMore(); // page 3 == page 2 again → nothing new
    await vm.loadMore(); // ignored: no more pages

    final s = c.read(provider);
    expect(s.items.map((m) => m.name), ['Title 1', 'Title 2', 'Title 3']);
    expect(s.hasMore, isFalse);
    expect(s.page, 3);
  });

  test('error keeps loaded items and can be retried', () async {
    final source = ListingSource.tvShows;
    final catalog = FakeCatalog()..failing.add(source);
    final c = await makeContainer(catalog: catalog);
    final provider = listingViewModelProvider(source);
    c.listen(provider, (_, _) {});
    await settle();
    expect(c.read(provider).error, isNotNull);

    catalog
      ..failing.clear()
      ..pages[source] = [
        [movie('x')],
      ];
    await c.read(provider.notifier).loadMore();
    expect(c.read(provider).error, isNull);
    expect(c.read(provider).items, hasLength(1));
  });
}
