import 'package:html/parser.dart' as html_parser;

import 'uaflix_parser.dart';

abstract final class UaserialsParser {
  static const referer = 'https://hdvbua.pro/';

  static List<String> searchCandidates(String html, String wanted) => [
    for (final item in html_parser.parse(html).querySelectorAll('.short-item'))
      if ((item.querySelector('a.short-img')?.attributes['href'] ?? '').isNotEmpty &&
          [
            item.querySelector('.th-title')?.text ?? '',
            item.querySelector('.th-title-oname')?.text ?? '',
          ].map(UaflixParser.normalize).contains(wanted))
        item.querySelector('a.short-img')!.attributes['href']!,
  ];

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

  static String? embedUrl(String page) {
    for (final f in html_parser.parse(page).querySelectorAll('iframe')) {
      final src = f.attributes['data-src'] ?? f.attributes['src'] ?? '';
      if (src.contains('/embed/')) return src.startsWith('//') ? 'https:$src' : src;
    }
    return null;
  }
}
