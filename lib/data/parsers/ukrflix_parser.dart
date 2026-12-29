import 'package:html/parser.dart' as html_parser;

import 'uaflix_parser.dart';

abstract final class UkrflixParser {
  static const referer = 'https://ukrflix.com/';

  static final _loc = RegExp(r'<loc>\s*([^<\s]+)\s*</loc>');

  static List<String> locs(String xml) => [for (final m in _loc.allMatches(xml)) m.group(1)!];

  static List<String> titleSitemaps(String indexXml) =>
      locs(indexXml).where((u) => u.contains('sitemap-news')).toList();

  static final _page = RegExp(r'/(?:[a-z_-]+)/\d+-([a-z0-9-]+)\.html$');

  static Map<String, List<String>> indexBySlug(Iterable<String> urls) {
    final out = <String, List<String>>{};
    for (final url in urls) {
      if (url.contains('/audio')) continue;
      final slug = _page.firstMatch(url)?.group(1);
      if (slug != null) (out[slug] ??= []).add(url);
    }
    return out;
  }

  static List<String> slugs(String title) => {
    for (final t in [title.replaceAll('.', ''), title]) UaflixParser.normalize(t).replaceAll(' ', '-'),
  }.where((s) => s.isNotEmpty && RegExp(r'^[a-z0-9-]+$').hasMatch(s)).toList();

  static bool yearMatches(String page, int? year) {
    if (year == null) return true;
    final y = int.tryParse(RegExp(r'"datePublished"\s*:\s*"(\d{4})').firstMatch(page)?.group(1) ?? '');
    return y == null || (y - year).abs() <= 1;
  }

  static String? embedUrl(String page) {
    for (final f in html_parser.parse(page).querySelectorAll('iframe')) {
      final src = f.attributes['data-src'] ?? f.attributes['src'] ?? '';
      if (src.contains('/serial/') || src.contains('/vod/')) return src.startsWith('//') ? 'https:$src' : src;
    }
    return null;
  }
}
