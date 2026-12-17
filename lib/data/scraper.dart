import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import '../core/site.dart';
import '../models/models.dart';

/// Scrapes the site's HTML. Selectors mirror the iOS app's repositories; when
/// something renders blank, re-check the live markup with curl first.
class Scraper {
  // ---------------------------------------------------------------- listings

  static ListingSource get movies =>
      ListingSource('All Movies', (p) => '${SiteDomain.baseUrl}/movies/page/$p');

  static ListingSource get tvShows =>
      ListingSource('All TV Shows', (p) => '${SiteDomain.baseUrl}/tv-series/page/$p');

  static ListingSource tag(TagRef tag) =>
      ListingSource(tag.name, (p) => '${SiteDomain.absolute(tag.url)}?page=$p');

  static List<TagRef> get genres => [
        for (final g in const [
          ('Action', '/genre/action'),
          ('Comedy', '/genre/comedy'),
          ('Drama', '/genre/drama'),
          ('Fantasy', '/genre/fantasy'),
          ('Horror', '/genre/horror'),
          ('Mystery', '/genre/mystery'),
          ('Animation', '/genre/animation'),
          ('Top IMDB', '/top-imdb'),
        ])
          TagRef(g.$1, '${SiteDomain.baseUrl}${g.$2}'),
      ];

  static Future<List<MovieItem>> listing(ListingSource source, int page) async {
    final doc = html_parser.parse(await Api.get(source.urlForPage(page)));
    return _parseFilms(doc.querySelectorAll('div.film-list div.item-film'));
  }

  static Future<List<MovieItem>> search(String keyword) async {
    final q = Uri.encodeQueryComponent(keyword.trim());
    final doc = html_parser.parse(await Api.get('${SiteDomain.baseUrl}/search?keyword=$q'));
    return _parseFilms(doc.querySelectorAll('div.film-list div.item-film'));
  }

  // -------------------------------------------------------------------- home

  static Future<({List<FeaturedItem> featured, List<(String, List<MovieItem>)> sections})> home() async {
    return parseHome(await Api.get('${SiteDomain.baseUrl}/home'));
  }

  static ({List<FeaturedItem> featured, List<(String, List<MovieItem>)> sections}) parseHome(String html) {
    final doc = html_parser.parse(html);

    // Parse each carousel slide as a unit — the swiper duplicates slides for
    // looping, so de-duplicate by link.
    final featured = <FeaturedItem>[];
    final seen = <String>{};
    for (final slide in doc.querySelectorAll('div.swiper-slide')) {
      final cover = slide.querySelector('div.slide-cover img');
      if (cover == null) continue;
      final caption = slide.querySelector('div.is-caption a[title]');
      var href = caption?.attributes['href'] ?? '';
      if (href.isEmpty) href = slide.querySelector('div.div-buttons a')?.attributes['href'] ?? '';
      final name = caption?.attributes['title'] ?? '';
      if (href.isEmpty || name.isEmpty) continue;
      final link = SiteDomain.absolute(href);
      if (!seen.add(link)) continue;
      final info = slide
          .querySelectorAll('div.is-caption span.item')
          .map((e) => e.text.trim())
          .where((t) => t.isNotEmpty)
          .take(3)
          .join(' · ');
      featured.add(FeaturedItem(
        name: name,
        backdrop: cover.attributes['src'] ?? '',
        link: link,
        info: info,
        description: slide.querySelector('p.description')?.text.trim() ?? '',
      ));
    }

    // Titled rows: "Latest Movies", "Latest TV Series", "Top Rated", …
    final sections = <(String, List<MovieItem>)>[];
    for (final section in doc.querySelectorAll('section')) {
      final title = section.querySelector('h2.heading-md')?.text.trim() ?? '';
      if (title.isEmpty) continue;
      final films = _parseFilms(section.querySelectorAll('div.item-film'));
      if (films.isNotEmpty) sections.add((title, films));
    }
    return (featured: featured, sections: sections);
  }

  // ----------------------------------------------------------------- details

  static Future<MovieDetails> details(String url) async {
    final link = SiteDomain.absolute(url);
    final doc = html_parser.parse(await Api.get(link));
    // The watch page has two `div.detail-elements` (player area first); use the
    // one holding the title.
    final d = doc
            .querySelectorAll('div.detail-elements')
            .where((e) => e.querySelector('.heading-xl') != null)
            .firstOrNull ??
        doc.querySelector('div.detail-elements');
    final others = d?.querySelector('div.others');
    final type = link.contains('/movie/') ? MediaType.movie : MediaType.tvShow;

    String itemText(String label) {
      for (final item in others?.querySelectorAll('div.item') ?? <Element>[]) {
        final name = item.querySelector('div.name')?.text.trim() ?? '';
        if (name.toLowerCase() == label.toLowerCase()) {
          return item.querySelector('div.item-body')?.text.trim().replaceAll(RegExp(r'\s+'), ' ') ?? '';
        }
      }
      return '';
    }

    List<TagRef> tags(String label) {
      for (final item in others?.querySelectorAll('div.item') ?? <Element>[]) {
        final name = item.querySelector('div.name')?.text.trim() ?? '';
        if (name.toLowerCase() != label.toLowerCase()) continue;
        return [
          for (final a in item.querySelectorAll('div.item-body a'))
            if (a.text.trim().isNotEmpty && (a.attributes['href'] ?? '').isNotEmpty)
              TagRef(a.text.trim(), SiteDomain.absolute(a.attributes['href']!)),
        ];
      }
      return const [];
    }

    final seasons = type == MediaType.tvShow ? await _seasons(doc) : const <Season>[];
    final related = _parseFilms(doc.querySelectorAll('div.swiper-slide div.item-film'))
        .where((m) => m.link != link)
        .toList();

    return MovieDetails(
      name: d?.querySelector('.heading-xl')?.text.trim() ?? '',
      thumbnail: d?.querySelector('img.film-thumbnail-img')?.attributes['src'] ?? '',
      link: link,
      type: type,
      description: d?.querySelector('div.description')?.text.trim() ?? '',
      quality: d?.querySelector('div.quality')?.text.trim() ?? '',
      duration: itemText('Duration'),
      imdb: itemText('IMDb'),
      release: itemText('Release'),
      genres: tags('Genres'),
      casts: tags('Casts'),
      countries: tags('Country'),
      productions: tags('Production'),
      years: tags('Year'),
      seasons: seasons,
      related: related,
    );
  }

  static Future<List<Season>> _seasons(Document doc) async {
    final elements = doc.querySelectorAll('div.is-seasons a.ss-item');
    return Future.wait(elements.map((e) async {
      final id = e.attributes['data-id'] ?? '';
      final title = e.text.trim().replaceAll(RegExp(r'\s+'), ' ');
      return Season(id: id, title: title, episodes: await _episodes(id));
    }));
  }

  static Future<List<Episode>> _episodes(String seasonId) async {
    try {
      final html = await Api.get('${SiteDomain.baseUrl}/ajax/ajax.php?episode=$seasonId');
      final doc = html_parser.parse(html);
      return [
        for (final a in doc.querySelectorAll('a.ep-item'))
          Episode(
            number: a.querySelector('span.number')?.text.trim() ?? '',
            name: a.querySelector('span.name')?.text.trim() ?? '',
            link: SiteDomain.absolute(a.attributes['href'] ?? ''),
          ),
      ];
    } catch (_) {
      return const [];
    }
  }

  // ----------------------------------------------------------------- servers

  /// Reads the streaming servers for a watch page (movie details URL or
  /// episode URL — on this site those are the watch pages).
  static Future<List<ServerOption>> servers(String watchUrl) async {
    final html = await Api.get(watchUrl);
    final match = RegExp(r"const pl_url = '([^']+)'").firstMatch(html);
    if (match == null) return const [];
    final doc = html_parser.parse(await Api.get(match.group(1)!));
    final result = <ServerOption>[];
    for (final a in doc.querySelectorAll('a.sv-item')) {
      final url = a.attributes['data-id'] ?? '';
      if (url.isEmpty) continue;
      var name = a.attributes['data-srv'] ?? a.text.trim();
      if (name.endsWith(' Selected')) name = name.substring(0, name.length - 9);
      result.add(ServerOption(name.trim(), url));
    }
    return result;
  }

  // ----------------------------------------------------------------- helpers

  /// Parses each `div.item-film` card as a self-contained unit.
  static List<MovieItem> _parseFilms(List<Element> cards) {
    final result = <MovieItem>[];
    final seen = <String>{};
    for (final card in cards) {
      final img = card.querySelector('img.film-thumbnail-img');
      final anchor = card.querySelector('h3.film-name a') ?? card.querySelector('a.film-mask');
      final href = anchor?.attributes['href'] ?? '';
      if (href.isEmpty) continue;
      final link = SiteDomain.absolute(href);
      if (!seen.add(link)) continue;
      final name = img?.attributes['alt'] ?? anchor?.attributes['title'] ?? anchor?.text.trim() ?? '';
      final infos = card
          .querySelectorAll('div.film-info span.item')
          .map((e) => e.text.trim())
          .where((t) => t.isNotEmpty)
          .toList();
      result.add(MovieItem(
        name: name,
        thumbnail: img?.attributes['src'] ?? img?.attributes['data-src'] ?? '',
        link: link,
        type: link.contains('/movie/') ? MediaType.movie : MediaType.tvShow,
        quality: card.querySelector('div.quality')?.text.trim() ?? '',
        info: infos.length > 1 ? infos.last : '',
      ));
    }
    return result;
  }
}
