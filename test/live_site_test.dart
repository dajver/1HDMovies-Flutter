// Hits the live site — run when something renders blank:
//   flutter test test/live_site_test.dart
@Tags(['live'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:one_hd_movies/core/site_domain.dart';
import 'package:one_hd_movies/data/network/html_client.dart';
import 'package:one_hd_movies/data/repositories/catalog_repository.dart';
import 'package:one_hd_movies/data/repositories/dub_repository.dart';
import 'package:one_hd_movies/data/repositories/stream_repository.dart';
import 'package:one_hd_movies/data/repositories/title_repository.dart';
import 'package:one_hd_movies/domain/catalog.dart';
import 'package:one_hd_movies/domain/dub.dart';
import 'package:one_hd_movies/domain/filter.dart';
import 'package:one_hd_movies/domain/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final client = HtmlClient();
  final catalog = CatalogRepository(client);
  final titles = TitleRepository(client);
  final streams = StreamRepository(client);
  final dubs = DubRepository(client);

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await SiteDomain.init();
  });

  test('domain probe: live host accepted, parked / dead ones rejected', () async {
    expect(await SiteDomain.probeHost('1hd.one'), '1hd.one');
    expect(await SiteDomain.probeHost('1hd.to'), isNull, reason: 'parked placeholder answers 200');
    expect(await SiteDomain.probeHost('1hd.zz-not-a-domain'), isNull);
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

  test('Ukrainian dub (UAFLIX): a movie and a series episode', () async {
    final movie = await dubs.dubs(const WatchPageInfo(title: 'Inception', year: 2010));
    expect(movie, isNotEmpty);
    expect(movie.first.streamUrl, contains('.m3u8'));
    final episode = await dubs.dubs(const WatchPageInfo(title: 'Breaking Bad', year: 2008, season: 1, episode: 1));
    expect(episode, isNotEmpty);
    expect(episode.first.name, startsWith('Українська'));
    expect(await dubs.dubs(const WatchPageInfo(title: 'Zzqx Nonexistent Title', year: 2020)), isEmpty);
  });

  test('Ukrainian dub (UAFLIX): a show with one page per episode', () async {
    final episode = await dubs.dubs(const WatchPageInfo(title: 'The Hawk', year: 2026, season: 1, episode: 2));
    expect(episode, isNotEmpty);
    expect(episode.first.streamUrl, contains('.m3u8'));
  });

  test('Ukrainian dub (UKRFLIX, via its sitemaps): a series episode', () async {
    final ukrflix = DubRepository(client, sites: const [DubSite.ukrflix]);
    final episode = await ukrflix.dubs(const WatchPageInfo(title: 'The Innocent', year: 2021, season: 1, episode: 2));
    expect(episode, isNotEmpty);
  });

  test('Ukrainian dub (UASerials, the fallback): a movie and a series episode', () async {
    final uaserials = DubRepository(client, sites: const [DubSite.uaserials]);
    final movie = await uaserials.dubs(const WatchPageInfo(title: 'The Punisher', year: 1989));
    expect(movie, isNotEmpty);
    expect(movie.first.referer, 'https://hdvbua.pro/');
    final episode = await uaserials.dubs(const WatchPageInfo(title: 'Breaking Bad', year: 2008, season: 3, episode: 2));
    expect(episode, isNotEmpty);
    expect(episode.every((d) => !d.name.toLowerCase().contains('субтитр')), isTrue);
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
