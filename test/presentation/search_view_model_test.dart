import 'package:flutter_test/flutter_test.dart';
import 'package:one_hd_movies/presentation/common/library_notifiers.dart';
import 'package:one_hd_movies/presentation/search/search_view_model.dart';

import 'fakes.dart';

void main() {
  test('typing is debounced into one search and is not saved to history', () async {
    final catalog = FakeCatalog()..searchResults['batman'] = [movie('b')];
    final c = await makeContainer(catalog: catalog);
    c.listen(searchViewModelProvider, (_, _) {});
    final vm = c.read(searchViewModelProvider.notifier);

    for (final q in ['b', 'ba', 'bat', 'batman']) {
      vm.onQueryChanged(q);
    }
    await Future<void>.delayed(SearchViewModel.debounce + const Duration(milliseconds: 50));

    expect(catalog.searches, ['batman']);
    expect(c.read(searchViewModelProvider).results.single.name, 'Title b');
    expect(c.read(searchHistoryProvider), isEmpty);
  });

  test('submit saves the query; shorter prefixes are replaced', () async {
    final c = await makeContainer(
      catalog: FakeCatalog(),
      prefs: {
        'search.history': ['aven', 'dune'],
      },
    );
    c.listen(searchViewModelProvider, (_, _) {});
    c.read(searchViewModelProvider.notifier).submit('avengers');
    await settle();

    expect(c.read(searchHistoryProvider), ['avengers', 'dune']);
  });

  test('empty query shows history, not "nothing found"', () async {
    final c = await makeContainer(catalog: FakeCatalog());
    c.listen(searchViewModelProvider, (_, _) {});
    c.read(searchViewModelProvider.notifier).clear();
    final s = c.read(searchViewModelProvider);
    expect(s.showsHistory, isTrue);
    expect(s.nothingFound, isFalse);
  });
}
