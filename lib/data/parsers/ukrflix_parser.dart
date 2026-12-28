import 'package:html/parser.dart' as html_parser;

import 'uaflix_parser.dart';

/// Pure parsing for UKRFLIX (ukrflix.com) — the third Ukrainian-dub source.
///
/// Its search sits behind a Cloudflare JavaScript challenge, but its pages and
/// sitemaps don't: the sitemaps (`sitemap.xml` → `sitemap-news-N.xml`) list
/// every title as `/<section>/<id>-<english-slug>.html`, and the slug is the
/// English title lowercased with hyphens — so titles are found by slug. The
/// player (ashdi.vip) is the same PlayerJS as UAFLIX's: `/vod/<id>` for a
/// movie, `/serial/<id>` for a show (dub → Сезон N → Серія N).
/// If dubs stop coming from here, re-check: the sitemap `<loc>` URLs, the
/// JSON-LD `datePublished`, and `iframe[data-src*=/serial/|/vod/]`.
abstract final class UkrflixParser {
  static const referer = 'https://ukrflix.com/';

  static final _loc = RegExp(r'<loc>\s*([^<\s]+)\s*</loc>');

  /// `<loc>` URLs of a sitemap (or a sitemap index).
  static List<String> locs(String xml) => [for (final m in _loc.allMatches(xml)) m.group(1)!];

  /// The title sitemaps named by the index (`sitemap-news-N.xml`).
  static List<String> titleSitemaps(String indexXml) =>
      locs(indexXml).where((u) => u.contains('sitemap-news')).toList();

  static final _page = RegExp(r'/(?:[a-z_-]+)/\d+-([a-z0-9-]+)\.html$');

  /// Title-page URLs by slug (audiobooks are skipped).
  static Map<String, List<String>> indexBySlug(Iterable<String> urls) {
    final out = <String, List<String>>{};
    for (final url in urls) {
      if (url.contains('/audio')) continue;
      final slug = _page.firstMatch(url)?.group(1);
      if (slug != null) (out[slug] ??= []).add(url);
    }
    return out;
  }

  /// Slugs a title may have ("He's Just Not That Into You" →
  /// "hes-just-not-that-into-you"; "P.S. I Love You" → "ps-i-love-you" or
  /// "p-s-i-love-you"). Empty when the title isn't Latin (nothing to match).
  static List<String> slugs(String title) => {
    for (final t in [title.replaceAll('.', ''), title]) UaflixParser.normalize(t).replaceAll(' ', '-'),
  }.where((s) => s.isNotEmpty && RegExp(r'^[a-z0-9-]+$').hasMatch(s)).toList();

  /// JSON-LD `"datePublished":"2021"`, ±1; unknown on either side → accept.
  static bool yearMatches(String page, int? year) {
    if (year == null) return true;
    final y = int.tryParse(RegExp(r'"datePublished"\s*:\s*"(\d{4})').firstMatch(page)?.group(1) ?? '');
    return y == null || (y - year).abs() <= 1;
  }

  /// The player iframe (lazy `data-src`): `/serial/…` or `/vod/…`.
  static String? embedUrl(String page) {
    for (final f in html_parser.parse(page).querySelectorAll('iframe')) {
      final src = f.attributes['data-src'] ?? f.attributes['src'] ?? '';
      if (src.contains('/serial/') || src.contains('/vod/')) return src.startsWith('//') ? 'https:$src' : src;
    }
    return null;
  }
}
