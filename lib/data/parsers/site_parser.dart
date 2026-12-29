import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

import '../../core/site_domain.dart';
import '../../domain/models.dart';

class SiteParser {
  const SiteParser._();

  static List<MovieItem> listing(String html) =>
      _films(html_parser.parse(html).querySelectorAll('div.film-list div.item-film'));

  static HomeContent home(String html) {
    final doc = html_parser.parse(html);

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
      featured.add(
        FeaturedItem(
          name: name,
          backdrop: cover.attributes['src'] ?? '',
          link: link,
          info: slide
              .querySelectorAll('div.is-caption span.item')
              .map((e) => e.text.trim())
              .where((t) => t.isNotEmpty)
              .take(3)
              .join(' · '),
          description: slide.querySelector('p.description')?.text.trim() ?? '',
        ),
      );
    }

    final sections = <(String, List<MovieItem>)>[];
    for (final section in doc.querySelectorAll('section')) {
      final title = section.querySelector('h2.heading-md')?.text.trim() ?? '';
      if (title.isEmpty) continue;
      final films = _films(section.querySelectorAll('div.item-film'));
      if (films.isNotEmpty) sections.add((title, films));
    }
    return HomeContent(featured: featured, sections: sections);
  }

  static MovieDetails details(String html, {required String link, List<Season> seasons = const []}) {
    final doc = html_parser.parse(html);
    final d =
        doc.querySelectorAll('div.detail-elements').where((e) => e.querySelector('.heading-xl') != null).firstOrNull ??
        doc.querySelector('div.detail-elements');
    final items = d?.querySelector('div.others')?.querySelectorAll('div.item') ?? const <Element>[];

    Element? item(String label) => items
        .where((i) => (i.querySelector('div.name')?.text.trim() ?? '').toLowerCase() == label.toLowerCase())
        .firstOrNull;

    String text(String label) =>
        item(label)?.querySelector('div.item-body')?.text.trim().replaceAll(RegExp(r'\s+'), ' ') ?? '';

    List<TagRef> tags(String label) => [
      for (final a in item(label)?.querySelectorAll('div.item-body a') ?? const <Element>[])
        if (a.text.trim().isNotEmpty && (a.attributes['href'] ?? '').isNotEmpty)
          TagRef(a.text.trim(), SiteDomain.absolute(a.attributes['href']!)),
    ];

    return MovieDetails(
      name: d?.querySelector('.heading-xl')?.text.trim() ?? '',
      thumbnail: d?.querySelector('img.film-thumbnail-img')?.attributes['src'] ?? '',
      link: link,
      type: link.contains('/movie/') ? MediaType.movie : MediaType.tvShow,
      description: d?.querySelector('div.description')?.text.trim() ?? '',
      quality: d?.querySelector('div.quality')?.text.trim() ?? '',
      duration: text('Duration'),
      imdb: text('IMDb'),
      release: text('Release'),
      genres: tags('Genres'),
      casts: tags('Casts'),
      countries: tags('Country'),
      productions: tags('Production'),
      years: tags('Year'),
      seasons: seasons,
      related: _films(doc.querySelectorAll('div.swiper-slide div.item-film')).where((m) => m.link != link).toList(),
    );
  }

  static List<(String, String)> seasonIds(String html) => [
    for (final e in html_parser.parse(html).querySelectorAll('div.is-seasons a.ss-item'))
      (e.attributes['data-id'] ?? '', e.text.trim().replaceAll(RegExp(r'\s+'), ' ')),
  ];

  static List<Episode> episodes(String html) => [
    for (final a in html_parser.parse(html).querySelectorAll('a.ep-item'))
      Episode(
        number: a.querySelector('span.number')?.text.trim() ?? '',
        name: a.querySelector('span.name')?.text.trim() ?? '',
        link: SiteDomain.absolute(a.attributes['href'] ?? ''),
      ),
  ];

  static String? serverListUrl(String html) => RegExp(r"const pl_url = '([^']+)'").firstMatch(html)?.group(1);

  static List<ServerOption> servers(String html) {
    final result = <ServerOption>[];
    for (final a in html_parser.parse(html).querySelectorAll('a.sv-item')) {
      final url = a.attributes['data-id'] ?? '';
      if (url.isEmpty) continue;
      var name = a.attributes['data-srv'] ?? a.text.trim();
      if (name.endsWith(' Selected')) name = name.substring(0, name.length - 9);
      result.add(ServerOption(name.trim(), url));
    }
    return result;
  }

  static List<MovieItem> _films(List<Element> cards) {
    final result = <MovieItem>[];
    final seen = <String>{};
    for (final card in cards) {
      final img = card.querySelector('img.film-thumbnail-img');
      final anchor = card.querySelector('h3.film-name a') ?? card.querySelector('a.film-mask');
      final href = anchor?.attributes['href'] ?? '';
      if (href.isEmpty) continue;
      final link = SiteDomain.absolute(href);
      if (!seen.add(link)) continue;
      final infos = card
          .querySelectorAll('div.film-info span.item')
          .map((e) => e.text.trim())
          .where((t) => t.isNotEmpty)
          .toList();
      result.add(
        MovieItem(
          name: img?.attributes['alt'] ?? anchor?.attributes['title'] ?? anchor?.text.trim() ?? '',
          thumbnail: img?.attributes['src'] ?? img?.attributes['data-src'] ?? '',
          link: link,
          type: link.contains('/movie/') ? MediaType.movie : MediaType.tvShow,
          quality: card.querySelector('div.quality')?.text.trim() ?? '',
          info: infos.length > 1 ? infos.last : '',
        ),
      );
    }
    return result;
  }
}
