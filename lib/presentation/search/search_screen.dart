import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../common/focusable.dart';
import '../common/ios_style.dart';
import '../common/library_notifiers.dart';
import '../common/movie_widgets.dart';
import 'search_view_model.dart';

/// `SearchView`. Owns only UI objects (text controller, focus); all logic is in
/// [SearchViewModel].
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _controller = TextEditingController();
  final _focus = FocusNode();

  SearchViewModel get _vm => ref.read(searchViewModelProvider.notifier);

  @override
  void initState() {
    super.initState();
    // With saved searches to pick from, don't cover them with the keyboard.
    if (ref.read(searchHistoryProvider).isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _runSaved(String query) {
    _focus.unfocus();
    _controller.text = query;
    _vm.runSaved(query);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(searchViewModelProvider);
    final regular = Ios.isRegular(context);

    final Widget content;
    if (s.showsHistory) {
      content = _RecentSearches(regular: regular, onPick: _runSaved);
    } else if (s.loading && s.results.isEmpty) {
      content = const Center(child: Spinner());
    } else if (s.error != null) {
      content = ErrorRetry(message: s.error!, onRetry: _vm.retry);
    } else if (s.nothingFound) {
      content = Center(
        child: Text('No results found', style: Ios.body.copyWith(color: Ios.gray)),
      );
    } else {
      // Opening a result means the query was worth keeping.
      // Results arrive while typing — don't pull focus out of the field.
      content = PosterGrid(movies: s.results, autofocusFirst: false, onOpen: (_) => _vm.resultOpened());
    }

    return Scaffold(
      appBar: iosNavBar(context, title: 'Search'),
      body: Column(
        children: [
          Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: regular ? 600 : double.infinity),
              child: Padding(padding: const EdgeInsets.all(16), child: _searchField(s.query)),
            ),
          ),
          Expanded(child: content),
        ],
      ),
    );
  }

  Widget _searchField(String query) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(color: Ios.grayA(0.2), borderRadius: BorderRadius.circular(10)),
      child: Row(
        children: [
          const Icon(CupertinoIcons.search, color: Ios.gray, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _controller,
              focusNode: _focus,
              autocorrect: false,
              textInputAction: TextInputAction.search,
              cursorColor: Ios.blue,
              style: Ios.body,
              onChanged: _vm.onQueryChanged,
              onSubmitted: _vm.submit,
              decoration: InputDecoration(
                hintText: 'Search movies, TV shows...',
                hintStyle: Ios.body.copyWith(color: Ios.gray),
                border: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
          if (query.isNotEmpty)
            GestureDetector(
              onTap: () {
                _controller.clear();
                _vm.clear();
              },
              child: const Icon(CupertinoIcons.xmark_circle_fill, color: Ios.gray, size: 20),
            ),
        ],
      ),
    );
  }
}

/// Inset-grouped "Recent Searches" list.
class _RecentSearches extends ConsumerWidget {
  final bool regular;
  final void Function(String) onPick;
  const _RecentSearches({required this.regular, required this.onPick});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final queries = ref.watch(searchHistoryProvider);
    final history = ref.read(searchHistoryProvider.notifier);
    if (queries.isEmpty) return const SizedBox.shrink();

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: regular ? 600 : double.infinity),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text('RECENT SEARCHES', style: Ios.caption.copyWith(color: Ios.gray, fontSize: 13)),
                  ),
                  IosFocusable(
                    onTap: history.clear,
                    builder: (_, highlighted) => FocusRing(
                      highlighted: highlighted,
                      radius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        child: Text('Clear', style: Ios.caption.copyWith(color: Ios.blue)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Column(
                children: [
                  for (var i = 0; i < queries.length; i++) ...[
                    if (i > 0) Divider(height: 0.5, thickness: 0.5, indent: 48, color: Ios.grayA(0.3)),
                    _row(queries[i], history),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(String query, SearchHistoryNotifier history) {
    return Dismissible(
      key: ValueKey(query),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => history.remove(query),
      background: Container(
        color: Ios.red,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: const Text('Delete', style: Ios.body),
      ),
      child: Material(
        color: Ios.grayA(0.15),
        // Remote: OK re-runs the search, holding OK removes it.
        child: IosFocusable(
          onTap: () => onPick(query),
          onLongPress: () => history.remove(query),
          builder: (_, highlighted) => FocusRing(
            highlighted: highlighted,
            radius: BorderRadius.zero,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
              child: Row(
                children: [
                  const Icon(CupertinoIcons.clock, color: Ios.gray, size: 20),
                  const SizedBox(width: 12),
                  Expanded(child: Text(query, style: Ios.body)),
                  GestureDetector(
                    onTap: () => history.remove(query),
                    child: const Padding(
                      padding: EdgeInsets.all(6),
                      child: Icon(CupertinoIcons.xmark, color: Ios.gray, size: 14),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
