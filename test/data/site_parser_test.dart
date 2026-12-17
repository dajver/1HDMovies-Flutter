import 'package:flutter_test/flutter_test.dart';
import 'package:one_hd_movies/data/parsers/site_parser.dart';
import 'package:one_hd_movies/domain/models.dart';

/// Offline parser tests against minimal hand-written markup that mirrors the
/// site's structure (only the elements the selectors rely on). When the site
/// changes, compare its live markup (curl + Config.userAgent) with these.

String card(String link, String name, {String type = 'Movie', String info = '2026', String quality = 'HD'}) => '''
  <div class="item-film">
    <a href="$link" class="film-mask"></a>
    <div class="film-thumbnail">
      <div class="badge-tag quality">$quality</div>
      <img class="film-thumbnail-img" src="https://img.example/$name.jpg" alt="$name">
    </div>
    <div class="film-detail">
      <h3 class="film-name"><a href="$link" title="$name">$name</a></h3>
      <div class="film-info"><span class="item">$type</span><span class="flex-grow"></span><span class="item">$info</span></div>
    </div>
  </div>''';

String slide(String link, String name, {bool cover = true}) => '''
  <div class="swiper-slide">
    ${cover ? '<div class="slide-cover"><img src="https://img.example/$name-wide.jpg" alt="$name"></div>' : ''}
    <div class="is-caption">
      <div class="film-info"><span class="item is-quality">HD</span><span class="item">Movie</span><span class="item">2026</span></div>
      <h2 class="heading-xl"><a href="$link" title="$name">$name</a></h2>
      <p class="description">About $name.</p>
      <div class="div-buttons"><a href="$link" class="btn-watch">Watch now</a></div>
    </div>
  </div>''';

String section(String title, List<String> cards) => '''
  <section class="section-film-list">
    <div class="section-header"><h2 class="heading-md">$title</h2></div>
    <div class="swiper-wrapper">${cards.map((c) => '<div class="swiper-slide">$c</div>').join()}</div>
  </section>''';

void main() {
  const movieA = 'https://1hd.one/movie/alpha-1/';
  const movieB = 'https://1hd.one/movie/beta-2/';
  const show = 'https://1hd.one/series/gamma-3/';

  test('home: carousel parsed per slide, looping clones and cover-less slides skipped', () {
    final html = '''
      <div id="slider"><div class="swiper-wrapper">
        ${slide(movieB, 'Beta')}${slide(movieA, 'Alpha')}${slide(movieB, 'Beta')}${slide(show, 'NoCover', cover: false)}
      </div></div>
      ${section('Latest Movies', [card(movieA, 'Alpha')])}
      ${section('Latest TV Series', [card(show, 'Gamma', type: 'TV Series', info: 'SS 2 / EPS 8')])}''';

    final h = SiteParser.home(html);
    expect(h.featured.map((f) => f.name), ['Beta', 'Alpha']);
    expect(h.featured.first.info, 'HD · Movie · 2026');
    expect(h.featured.first.backdrop, 'https://img.example/Beta-wide.jpg');
    expect(h.featured.first.description, 'About Beta.');
    expect(h.sections.map((s) => s.$1), ['Latest Movies', 'Latest TV Series']);
  });

  test('cards: type from link, info is year or SS/EPS, duplicates dropped', () {
    final html = '''<div class="film-list">
        ${card(movieA, 'Alpha')}${card(movieA, 'Alpha')}${card(show, 'Gamma', type: 'TV Series', info: 'SS 2 / EPS 8')}
      </div>''';
    final items = SiteParser.listing(html);
    expect(items, hasLength(2));
    expect(items.first.type, MediaType.movie);
    expect(items.first.quality, 'HD');
    expect(items.first.info, '2026');
    expect(items.last.type, MediaType.tvShow);
    expect(items.last.info, 'SS 2 / EPS 8');
  });

  test('details: uses the detail block that holds the title; tags by label', () {
    const html = '''
      <section class="is-watch"><div class="detail-elements"><div id="watch-area"></div></div></section>
      <section class="is-detail">
        <div class="detail-elements">
          <div class="quality">HD</div>
          <img class="film-thumbnail-img" src="https://img.example/alpha.jpg">
          <h2 class="heading-xl">Alpha</h2>
          <div class="description"> A film. </div>
          <div class="others">
            <div class="item item-casts"><div class="name">Casts</div>
              <div class="item-body"><a href="https://1hd.one/actor/ann/">Ann</a>, <a href="/actor/bob/">Bob</a></div></div>
            <div class="item item-genres"><div class="name">Genres</div>
              <div class="item-body"><a href="https://1hd.one/genre/drama/">Drama</a></div></div>
            <div class="item"><div class="name">Duration</div><div class="item-body"><span>104 min</span></div></div>
            <div class="item"><div class="name">Year</div><div class="item-body"><a href="/year/2026/">2026</a></div></div>
          </div>
        </div>
      </section>
      <div class="swiper-slide">${''}</div>''';

    final d = SiteParser.details(html, link: movieA);
    expect(d.name, 'Alpha');
    expect(d.type, MediaType.movie);
    expect(d.quality, 'HD');
    expect(d.description, 'A film.');
    expect(d.duration, '104 min');
    expect(d.casts.map((t) => t.name), ['Ann', 'Bob']);
    expect(d.casts.last.url, startsWith('https://'), reason: 'relative hrefs become absolute');
    expect(d.genres.single.name, 'Drama');
    expect(d.years.single.name, '2026');
  });

  test('show page: season ids/titles and the server-list URL', () {
    const html = '''
      <div class="is-seasons">
        <a data-ss="1" data-id="abc==" class="ss-item active">Season  1</a>
        <a data-ss="2" data-id="def==" class="ss-item">Season  2</a>
      </div>
      <script>const pl_url = 'https://1hd.one/ajax/ajax.php?vdkz=xyz';</script>''';
    expect(SiteParser.seasonIds(html), [('abc==', 'Season 1'), ('def==', 'Season 2')]);
    expect(SiteParser.serverListUrl(html), 'https://1hd.one/ajax/ajax.php?vdkz=xyz');
    expect(SiteParser.serverListUrl('<p>no player</p>'), isNull);
  });

  test('servers: name from data-srv (or text minus "Selected"), embed from data-id', () {
    const html = '''
      <a class="sv-item active" data-srv="UpCloud" data-id="https://embed.example/a/">UpCloud Selected</a>
      <a class="sv-item" data-id="https://embed.example/b/">Vidcloud Selected</a>
      <a class="sv-item" data-srv="Empty" data-id="">Empty</a>''';
    final servers = SiteParser.servers(html);
    expect(servers.map((s) => s.name), ['UpCloud', 'Vidcloud']);
    expect(servers.first.embedUrl, 'https://embed.example/a/');
  });

  test('episodes from the AJAX fragment', () {
    const html = '''
      <a href="https://1hd.one/series/gamma-3/1-1/" class=" ep-item"><span class="number">Episode 1 </span>
      <span class="name sum"> &nbsp; Pilot</span></a>''';
    final eps = SiteParser.episodes(html);
    expect(eps.single.number, 'Episode 1');
    expect(eps.single.name, 'Pilot');
    expect(eps.single.label, 'Episode 1 · Pilot');
  });
}
