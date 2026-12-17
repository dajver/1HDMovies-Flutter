import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../domain/models.dart';
import '../common/library_notifiers.dart';

class SearchState {
  final String query;
  final List<MovieItem> results;
  final bool loading;
  final String? error;

  const SearchState({this.query = '', this.results = const [], this.loading = false, this.error});

  bool get showsHistory => query.trim().isEmpty;
  bool get nothingFound => !showsHistory && !loading && error == null && results.isEmpty;
}

/// Live, debounced search (`SearchViewModel`). Queries are saved to history
/// only on submit or when a result is opened — never per keystroke.
class SearchViewModel extends Notifier<SearchState> {
  static const debounce = Duration(milliseconds: 400);

  Timer? _debounce;
  int _requestId = 0;

  @override
  SearchState build() {
    ref.onDispose(() => _debounce?.cancel());
    return const SearchState();
  }

  void onQueryChanged(String text) {
    state = SearchState(query: text, results: state.results, loading: state.loading);
    _debounce?.cancel();
    _debounce = Timer(debounce, () => _search(text));
  }

  void submit(String text) {
    _debounce?.cancel();
    ref.read(searchHistoryProvider.notifier).save(text);
    _search(text);
  }

  /// Re-runs a query picked from Recent Searches.
  void runSaved(String query) {
    _debounce?.cancel();
    state = SearchState(query: query);
    _search(query);
  }

  void clear() {
    _debounce?.cancel();
    _requestId++;
    state = const SearchState();
  }

  void resultOpened() => ref.read(searchHistoryProvider.notifier).save(state.query);

  Future<void> retry() => _search(state.query);

  Future<void> _search(String text) async {
    final query = text.trim();
    final id = ++_requestId;
    if (query.isEmpty) {
      state = const SearchState();
      return;
    }
    state = SearchState(query: text, results: state.results, loading: true);
    try {
      final results = await ref.read(catalogRepositoryProvider).search(query);
      if (ref.mounted && id == _requestId) state = SearchState(query: text, results: results);
    } catch (_) {
      if (ref.mounted && id == _requestId) state = SearchState(query: text, error: 'Search failed.');
    }
  }
}

final searchViewModelProvider = NotifierProvider.autoDispose<SearchViewModel, SearchState>(SearchViewModel.new);
