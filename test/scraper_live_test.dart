// Hits the live site — run with: flutter test test/scraper_live_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:one_hd_movies/core/site.dart';
import 'package:one_hd_movies/data/scraper.dart';
import 'package:one_hd_movies/models/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await SiteDomain.init();
  });

  test('home', () async {
    final h = await Scraper.home();
    print('featured ${h.featured.length}: ${h.featured.first.name} | ${h.featured.first.info}');
    print('sections ${h.sections.map((s) => '${s.$1}:${s.$2.length}')}');
    expect(h.featured, isNotEmpty);
    expect(h.sections, isNotEmpty);
  });

  test('listings + pagination + genre', () async {
    final m1 = await Scraper.listing(Scraper.movies, 1);
    final m2 = await Scraper.listing(Scraper.movies, 2);
    final tv = await Scraper.listing(Scraper.tvShows, 1);
    final g = await Scraper.listing(Scraper.tag(Scraper.genres.first), 2);
    print('movies p1 ${m1.length} p2 ${m2.length} tv ${tv.length} (${tv.first.name} ${tv.first.info}) genre ${g.length}');
    expect(m1.first.link, isNot(m2.first.link));
    expect(tv.first.type, MediaType.tvShow);
    expect(g, isNotEmpty);
  });

  test('search', () async {
    final r = await Scraper.search('batman');
    print('search ${r.length}: ${r.first.name}');
    expect(r, isNotEmpty);
  });

  test('movie details + servers', () async {
    final m = (await Scraper.listing(Scraper.movies, 1)).first;
    final d = await Scraper.details(m.link);
    print('movie "${d.name}" ${d.release} ${d.duration} imdb=${d.imdb} genres=${d.genres.map((e) => e.name)} cast=${d.casts.length} related=${d.related.length}');
    expect(d.name, isNotEmpty);
    final s = await Scraper.servers(d.link);
    print('servers: ${s.map((e) => '${e.name}=${e.embedUrl}').join(', ')}');
    expect(s, isNotEmpty);
  });

  test('show details + episodes + servers', () async {
    final d = await Scraper.details('https://1hd.one/series/where-s-wanda-79363/');
    print('show "${d.name}" seasons=${d.seasons.map((s) => '${s.title}:${s.episodes.length}')}');
    print('ep: ${d.seasons.first.episodes.first.label} ${d.seasons.first.episodes.first.link}');
    expect(d.seasons.first.episodes, isNotEmpty);
    final s = await Scraper.servers(d.seasons.first.episodes.first.link);
    print('episode servers: ${s.map((e) => e.name).join(', ')}');
    expect(s, isNotEmpty);
  });
}
