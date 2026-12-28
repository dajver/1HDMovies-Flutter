import 'package:html/parser.dart' as html_parser;

import 'uaflix_parser.dart';

/// Pure parsing for UASerials (uaserials.my, formerly .pro) — the second
/// Ukrainian-dub source, tried when UAFLIX has nothing. Its player (hdvbua.pro)
/// is the same PlayerJS as UAFLIX's, so the `file:` value is read by
/// [UaflixParser.fileValue] / [UaflixParser.parseMovie] / [UaflixParser.parsePlaylist].
/// If dubs stop coming from here, re-check: `.short-item` with `a.short-img`,
/// `.th-title` + `.th-title-oname`; on a details page `.oname`, the `Рік:`
/// line and `iframe[data-src*=/embed/]`.
abstract final class UaserialsParser {
  static const referer = 'https://hdvbua.pro/';

  /// Search results whose Ukrainian or original title matches [wanted] exactly
  /// (after [UaflixParser.normalize]). A show's per-season pages ("Назва
  /// (Сезон 2)") match by their original title.
  static List<String> searchCandidates(String html, String wanted) => [
    for (final item in html_parser.parse(html).querySelectorAll('.short-item'))
      if ((item.querySelector('a.short-img')?.attributes['href'] ?? '').isNotEmpty &&
          [
            item.querySelector('.th-title')?.text ?? '',
            item.querySelector('.th-title-oname')?.text ?? '',
          ].map(UaflixParser.normalize).contains(wanted))
        item.querySelector('a.short-img')!.attributes['href']!,
  ];

  /// `<li><span>Рік:</span> <a href="…/year/2018/">2018</a></li>`; unknown on
  /// either side → accept.
  static bool yearMatches(String page, int? year) {
    if (year == null) return true;
    for (final li in html_parser.parse(page).querySelectorAll('li')) {
      final label = li.querySelector('span')?.text.trim() ?? '';
      if (!label.startsWith('Рік')) continue;
      final y = int.tryParse(RegExp(r'\b(19|20)\d{2}\b').firstMatch(li.text)?.group(0) ?? '');
      return y == null || (y - year).abs() <= 1;
    }
    return true;
  }

  /// The player iframe (`https://hdvbua.pro/embed/<id>/…`, lazy-loaded via
  /// `data-src`); the trailer iframe is skipped.
  static String? embedUrl(String page) {
    for (final f in html_parser.parse(page).querySelectorAll('iframe')) {
      final src = f.attributes['data-src'] ?? f.attributes['src'] ?? '';
      if (src.contains('/embed/')) return src.startsWith('//') ? 'https:$src' : src;
    }
    return null;
  }
}
