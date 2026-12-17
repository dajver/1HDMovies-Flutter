import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:one_hd_movies/data/providers.dart';
import 'package:one_hd_movies/data/repositories/catalog_repository.dart';
import 'package:one_hd_movies/domain/catalog.dart';
import 'package:one_hd_movies/domain/filter.dart';
import 'package:one_hd_movies/domain/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

MovieItem movie(String id, {MediaType type = MediaType.movie}) => MovieItem(
      name: 'Title $id',
      thumbnail: '',
      link: 'https://1hd.one/${type == MediaType.movie ? 'movie' : 'series'}/$id/',
      type: type,
    );

/// In-memory catalogue: answers from maps, can be told to fail.
class FakeCatalog implements CatalogRepository {
  HomeContent homeContent = const HomeContent(featured: [], sections: []);
  bool failHome = false;
  final Map<ListingSource, List<List<MovieItem>>> pages = {};
  final Set<ListingSource> failing = {};
  final Map<String, List<MovieItem>> searchResults = {};
  final List<String> searches = [];

  @override
  Future<HomeContent> home() async {
    if (failHome) throw Exception('offline');
    return homeContent;
  }

  @override
  Future<List<MovieItem>> listing(ListingSource source, int page) async {
    if (failing.contains(source)) throw Exception('broken page');
    final p = pages[source] ?? const [];
    // Like the site: past the end it serves the last page again.
    return p.isEmpty ? const [] : p[(page - 1).clamp(0, p.length - 1)];
  }

  /// Filtered results by (filters, movies?) → pages.
  final Map<(FilterOptions, bool), List<List<MovieItem>>> filteredPages = {};
  final List<(FilterOptions, bool, int)> filteredCalls = [];

  @override
  Future<List<MovieItem>> filtered(FilterOptions filters, {required bool movies, required int page}) async {
    filteredCalls.add((filters, movies, page));
    final p = filteredPages[(filters, movies)] ?? const [];
    return p.isEmpty ? const [] : p[(page - 1).clamp(0, p.length - 1)];
  }

  @override
  Future<List<MovieItem>> search(String keyword) async {
    searches.add(keyword);
    return searchResults[keyword] ?? const [];
  }
}

Future<ProviderContainer> makeContainer({FakeCatalog? catalog, Map<String, Object> prefs = const {}}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final sp = await SharedPreferences.getInstance();
  return ProviderContainer.test(overrides: [
    sharedPreferencesProvider.overrideWithValue(sp),
    if (catalog != null) catalogRepositoryProvider.overrideWithValue(catalog),
  ]);
}

/// Lets queued microtasks / repository futures complete.
Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 10));

MovieDetails details(String id) => MovieDetails(
      name: 'Title $id',
      thumbnail: '',
      link: 'https://1hd.one/movie/$id/',
      type: MediaType.movie,
      description: '',
      quality: 'HD',
      duration: '',
      imdb: '',
      release: '2026-01-01',
      genres: const [TagRef('Drama', '/genre/drama')],
      casts: const [],
      countries: const [],
      productions: const [],
      years: const [],
      seasons: const [],
      related: const [],
    );
