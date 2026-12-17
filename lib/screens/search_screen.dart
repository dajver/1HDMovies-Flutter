import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../data/scraper.dart';
import '../data/storage.dart';
import '../models/models.dart';
import '../ui/ios_style.dart';
import '../widgets/movie_widgets.dart';

/// Live search with recent searches (`SearchView`).
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  Timer? _debounce;
  List<MovieItem> _results = [];
  bool _loading = false;
  String? _error;
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    // With saved searches to pick from, don't cover them with the keyboard.
    if (SearchHistory.instance.queries.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onChanged(String text) {
    setState(() {}); // clear button visibility
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () => _search(text));
  }

  Future<void> _search(String text) async {
    final query = text.trim();
    final id = ++_requestId;
    if (query.isEmpty) {
      setState(() {
        _results = [];
        _loading = false;
        _error = null;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await Scraper.search(query);
      if (mounted && id == _requestId) setState(() => _results = r);
    } catch (_) {
      if (mounted && id == _requestId) setState(() => _error = 'Search failed.');
    } finally {
      if (mounted && id == _requestId) setState(() => _loading = false);
    }
  }

  void _runSaved(String query) {
    _focus.unfocus();
    _controller.text = query;
    _search(query);
  }

  @override
  Widget build(BuildContext context) {
    final regular = Ios.isRegular(context);
    final text = _controller.text;

    Widget content;
    if (text.isEmpty) {
      content = _recentSearches(regular);
    } else if (_loading && _results.isEmpty) {
      content = const Center(child: Spinner());
    } else if (_error != null) {
      content = ErrorRetry(message: _error!, onRetry: () => _search(text));
    } else if (_results.isEmpty) {
      content = Center(child: Text('No results found', style: Ios.body.copyWith(color: Ios.gray)));
    } else {
      // Opening a result means the query was worth keeping.
      content = PosterGrid(movies: _results, onOpen: (_) => SearchHistory.instance.save(text));
    }

    return Scaffold(
      appBar: iosNavBar(context, title: 'Search'),
      body: Column(
        children: [
          Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: regular ? 600 : double.infinity),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: _searchField(),
              ),
            ),
          ),
          Expanded(child: content),
        ],
      ),
    );
  }

  Widget _searchField() {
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
              onChanged: _onChanged,
              onSubmitted: (q) {
                SearchHistory.instance.save(q);
                _search(q);
              },
              decoration: InputDecoration(
                hintText: 'Search movies, TV shows...',
                hintStyle: Ios.body.copyWith(color: Ios.gray),
                border: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
          if (_controller.text.isNotEmpty)
            GestureDetector(
              onTap: () {
                _controller.clear();
                _search('');
              },
              child: const Icon(CupertinoIcons.xmark_circle_fill, color: Ios.gray, size: 20),
            ),
        ],
      ),
    );
  }

  /// Inset-grouped "Recent Searches" list.
  Widget _recentSearches(bool regular) {
    return ListenableBuilder(
      listenable: SearchHistory.instance,
      builder: (context, _) {
        final queries = SearchHistory.instance.queries;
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
                        child: Text('RECENT SEARCHES',
                            style: Ios.caption.copyWith(color: Ios.gray, fontSize: 13)),
                      ),
                      GestureDetector(
                        onTap: SearchHistory.instance.clear,
                        child: Text('Clear', style: Ios.caption.copyWith(color: Ios.blue)),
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
                        _historyRow(queries[i]),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _historyRow(String query) {
    return Dismissible(
      key: ValueKey(query),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => SearchHistory.instance.remove(query),
      background: Container(
        color: Ios.red,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: const Text('Delete', style: Ios.body),
      ),
      child: Material(
        color: Ios.grayA(0.15),
        child: InkWell(
          onTap: () => _runSaved(query),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            child: Row(
              children: [
                const Icon(CupertinoIcons.clock, color: Ios.gray, size: 20),
                const SizedBox(width: 12),
                Expanded(child: Text(query, style: Ios.body)),
                GestureDetector(
                  onTap: () => SearchHistory.instance.remove(query),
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
    );
  }
}
