// Hits the live site — run when something renders blank:
//   flutter test test/live_site_test.dart
@Tags(['live'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:one_hd_movies/core/site_domain.dart';
import 'package:one_hd_movies/data/network/html_client.dart';
import 'package:one_hd_movies/data/repositories/catalog_repository.dart';
import 'package:one_hd_movies/data/repositories/stream_repository.dart';
import 'package:one_hd_movies/data/repositories/title_repository.dart';
import 'package:one_hd_movies/domain/catalog.dart';
import 'package:one_hd_movies/domain/filter.dart';
import 'package:one_hd_movies/domain/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final client = HtmlClient();
  final catalog = CatalogRepository(client);
  final titles = TitleRepository(client);
  final streams = StreamRepository(client);

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await SiteDomain.init();
  });

  test('home', () async {
    final h = await catalog.home();
    expect(h.featured, isNotEmpty);
    expect(h.sections, isNotEmpty);
  });

  test('listings, pagination, genre, search', () async {
    final m1 = await catalog.listing(ListingSource.movies, 1);
    final m2 = await catalog.listing(ListingSource.movies, 2);
    expect(m1.first.link, isNot(m2.first.link));
    expect((await catalog.listing(ListingSource.tvShows, 1)).first.type, MediaType.tvShow);
    expect(await catalog.listing(ListingSource.tag(dashboardGenres.first), 2), isNotEmpty);
    expect(await catalog.search('batman'), isNotEmpty);
  });

  test('filters narrow the catalogue', () async {
    final all = await catalog.listing(ListingSource.movies, 1);
    final japan = await catalog.filtered(const FilterOptions(country: 'Japan'), movies: true, page: 1);
    expect(japan, isNotEmpty);
    expect(japan.first.link, isNot(all.first.link));
    expect(japan.every((m) => m.type == MediaType.movie), isTrue);
  });

  test('movie details + servers', () async {
    final m = (await catalog.listing(ListingSource.movies, 1)).first;
    final d = await titles.details(m.link);
    expect(d.name, isNotEmpty);
    expect(await streams.servers(d.link), isNotEmpty);
  });

  test('show details + episodes + servers', () async {
    final show = (await catalog.listing(ListingSource.tvShows, 1)).first;
    final d = await titles.details(show.link);
    expect(d.seasons, isNotEmpty);
    expect(d.seasons.first.episodes, isNotEmpty);
    expect(await streams.servers(d.seasons.first.episodes.first.link), isNotEmpty);
  });
}
