import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:one_hd_movies/data/parsers/site_parser.dart';
import 'package:one_hd_movies/domain/models.dart';

/// Offline: parses pages saved from the site into test/fixtures/.
void main() {
  String fixture(String name) => File('test/fixtures/$name').readAsStringSync();

  test('home: carousel is de-duplicated and rows keep their titles', () {
    final h = SiteParser.home(fixture('home.html'));
    expect(h.featured, hasLength(20));
    expect(h.featured.map((f) => f.link).toSet(), hasLength(20));
    expect(h.featured.first.name, 'The Hunger Games: Sunrise on the Reaping');
    expect(h.featured.first.info, 'HD · Movie · 2026');
    expect(h.sections.map((s) => s.$1), ['Latest Movies', 'Latest TV Series', 'Top Rated']);
  });

  test('film cards: type from link, info is year or SS/EPS', () {
    final rows = SiteParser.home(fixture('home.html')).sections;
    final movie = rows.first.$2.first;
    expect(movie.type, MediaType.movie);
    expect(movie.quality, 'HD');
    expect(movie.info, matches(RegExp(r'^\d{4}$')));
    final show = rows[1].$2.first;
    expect(show.type, MediaType.tvShow);
    expect(show.info, startsWith('SS '));
  });

  test('details: picks the detail block holding the title, parses tags', () {
    const link = 'https://1hd.one/movie/the-hunger-games-sunrise-on-the-reaping-56664/';
    final d = SiteParser.details(fixture('movie.html'), link: link);
    expect(d.name, 'The Hunger Games: Sunrise on the Reaping');
    expect(d.type, MediaType.movie);
    expect(d.genres, isNotEmpty);
    expect(d.genres.first.url, startsWith('https://'));
  });

  test('show page: season ids and watch-page server list URL', () {
    final seasons = SiteParser.seasonIds(fixture('show.html'));
    expect(seasons.map((s) => s.$2), ['Season 1', 'Season 2']);
    expect(seasons.every((s) => s.$1.isNotEmpty), isTrue);
    expect(SiteParser.serverListUrl(fixture('show.html')), contains('/ajax/ajax.php?'));
  });

  test('servers: name from data-srv, embed from data-id', () {
    final servers = SiteParser.servers(fixture('servers.html'));
    expect(servers.map((s) => s.name), ['UpCloud', 'Vidmoly', 'Vidcore', 'Vidcloud', 'Vidfast']);
    expect(servers.first.embedUrl, startsWith('https://'));
  });

  test('episodes from the AJAX fragment', () {
    const html = '''
      <a href="https://1hd.one/series/x-1/1-1/" class=" ep-item"><span class="number">Episode 1 </span>
      <span class="name sum"> &nbsp; The Klatts</span></a>''';
    final eps = SiteParser.episodes(html);
    expect(eps.single.number, 'Episode 1');
    expect(eps.single.name, 'The Klatts');
    expect(eps.single.label, 'Episode 1 · The Klatts');
  });
}
