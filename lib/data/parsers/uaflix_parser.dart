import 'dart:convert';

import 'package:html/parser.dart' as html_parser;

import '../../domain/dub.dart';

/// One episode's stream in a UAFLIX series playlist.
class DubEpisodeStream {
  final String dub;
  final int season;
  final int episode;
  final String url;
  const DubEpisodeStream({required this.dub, required this.season, required this.episode, required this.url});
}

/// Pure parsing for the Ukrainian-dub lookup (port of iOS
/// `UkrainianDubRepository` / `WatchPageInfo`). If dubs stop appearing,
/// re-check UAFLIX markup: `a.sres-wrap` + `h2`, `iframe[src*=/vod/|/serial/]`,
/// and the embed's `file:` value.
abstract final class UaflixParser {
  static const referer = 'https://uafix.net/';

  /// `<title>1HD | Watch Inception (2010) Online free on 1HD</title>` + the URL.
  static WatchPageInfo? watchPageInfo(String html, String url) {
    final rawTitle = html_parser.parse(html).querySelector('title')?.text ?? '';
    String title;
    int? year;
    final withYear = RegExp(r'Watch (.+) \((\d{4})\) Online').firstMatch(rawTitle);
    if (withYear != null) {
      title = withYear.group(1)!;
      year = int.tryParse(withYear.group(2)!);
    } else {
      final plain = RegExp(r'Watch (.+?) Online').firstMatch(rawTitle);
      if (plain == null) return null;
      title = plain.group(1)!;
    }
    final se = RegExp(r'/(\d+)-(\d+)/?$').firstMatch(url);
    title = title.trim();
    if (title.isEmpty) return null;
    return WatchPageInfo(
      title: title,
      year: year,
      season: se == null ? null : int.parse(se.group(1)!),
      episode: se == null ? null : int.parse(se.group(2)!),
    );
  }

  /// Lowercased letters/digits separated by single spaces
  /// ("Ocean's Eleven" → "oceans eleven", "Fast & Furious" → "fast and furious").
  static String normalize(String s) {
    final folded = _stripDiacritics(s.replaceAll('&', ' and ').toLowerCase());
    final out = StringBuffer();
    for (final rune in folded.runes) {
      final ch = String.fromCharCode(rune);
      if (_isLetterOrDigit(ch)) {
        out.write(ch);
      } else if (RegExp(r'[\s\-:,./]').hasMatch(ch)) {
        out.write(' ');
      } // apostrophes and other punctuation are dropped
    }
    return out.toString().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).join(' ');
  }

  static bool _isLetterOrDigit(String ch) => RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(ch);

  static const _diacritics = {
    'à': 'a',
    'á': 'a',
    'â': 'a',
    'ã': 'a',
    'ä': 'a',
    'å': 'a',
    'ç': 'c',
    'è': 'e',
    'é': 'e',
    'ê': 'e',
    'ë': 'e',
    'ì': 'i',
    'í': 'i',
    'î': 'i',
    'ï': 'i',
    'ñ': 'n',
    'ò': 'o',
    'ó': 'o',
    'ô': 'o',
    'õ': 'o',
    'ö': 'o',
    'ø': 'o',
    'ù': 'u',
    'ú': 'u',
    'û': 'u',
    'ü': 'u',
    'ý': 'y',
    'ÿ': 'y',
    'š': 's',
    'ž': 'z',
  };

  static String _stripDiacritics(String s) => s.split('').map((c) => _diacritics[c] ?? c).join();

  /// Search results whose "Українська назва / English Title" heading has a part
  /// that matches [wanted] exactly (the site's search itself is fuzzy).
  static List<String> searchCandidates(String html, String wanted) => [
    for (final a in html_parser.parse(html).querySelectorAll('a.sres-wrap'))
      if ((a.attributes['href'] ?? '').isNotEmpty &&
          (a.querySelector('h2')?.text ?? '').split(' / ').map(normalize).contains(wanted))
        a.attributes['href']!,
  ];

  /// The details page states the year in its meta tags ("Початок (фільм 2010)").
  /// Unknown on either side → accept.
  static bool yearMatches(String page, int? year) {
    if (year == null) return true;
    final doc = html_parser.parse(page);
    final meta = [
      doc.querySelector('meta[property="og:title"]')?.attributes['content'] ?? '',
      doc.querySelector('meta[name="description"]')?.attributes['content'] ?? '',
      doc.querySelector('meta[itemprop="description"]')?.attributes['content'] ?? '',
    ].join(' ');
    final years = RegExp(r'\b(19\d{2}|20\d{2})\b').allMatches(meta).map((m) => int.parse(m.group(1)!)).toList();
    if (years.isEmpty) return true;
    return years.any((y) => (y - year).abs() <= 1);
  }

  /// The player iframe: `/vod/<id>` (a movie) or `/serial/<id>` (a show).
  static String? embedUrl(String page) {
    for (final f in html_parser.parse(page).querySelectorAll('iframe[src]')) {
      final src = f.attributes['src']!;
      if (src.contains('/serial/') || src.contains('/vod/')) return src.startsWith('//') ? 'https:$src' : src;
    }
    return null;
  }

  /// Newer shows have no season playlist: each episode is its own page
  /// (`<show>/season-01-episode-02/`) with ordinary `/vod/` players.
  static bool hasEpisodePages(String showPage) => _episodeLink.hasMatch(showPage);

  static final _episodeLink = RegExp(r'''href=["'][^"']*/season-\d+-episode-\d+/?["']''');

  /// That episode's page: the show page's own link when there is one, else the
  /// site's usual `season-SS-episode-EE/` path under [showUrl].
  static String episodePageUrl(String showPage, String showUrl, int season, int episode) {
    final link = RegExp('href=["\']([^"\']*/season-0*$season-episode-0*$episode/?)["\']')
        .firstMatch(showPage)
        ?.group(1);
    if (link != null) return link.startsWith('http') ? link : 'https://uafix.net$link';
    String two(int n) => n.toString().padLeft(2, '0');
    final base = showUrl.endsWith('/') ? showUrl : '$showUrl/';
    return '${base}season-${two(season)}-episode-${two(episode)}/';
  }

  /// The `/vod/` players of a page, minus subtitle-only ones: player tabs
  /// («Плеєр 1», «Плеєр 2 (субтитри)») pair up with the `.tabs-b` boxes in
  /// order.
  static List<String> dubEmbeds(String page) {
    final doc = html_parser.parse(page);
    final labels = doc.querySelectorAll('.tabs-sel .tabs-link').map((e) => e.text).toList();
    final boxes = doc.querySelectorAll('.tabs-b');
    final out = <String>[];
    if (boxes.isNotEmpty) {
      for (var i = 0; i < boxes.length; i++) {
        if (i < labels.length && isSubtitlesOnly(labels[i])) continue;
        final src = boxes[i].querySelector('iframe[src*="/vod/"]')?.attributes['src'];
        if (src != null) out.add(src.startsWith('//') ? 'https:$src' : src);
      }
      return out;
    }
    for (final f in doc.querySelectorAll('iframe[src*="/vod/"]')) {
      final src = f.attributes['src']!;
      out.add(src.startsWith('//') ? 'https:$src' : src);
    }
    return out;
  }

  /// The player config's `file:` value — a URL (movies) or a JSON playlist (series).
  static String? fileValue(String html) {
    final m = RegExp(r'''file\s*:\s*(['"])''').firstMatch(html);
    if (m == null) return null;
    final quote = m.group(1)!;
    final rest = html.substring(m.end);
    if (rest.startsWith('[')) {
      // Ukrainian titles contain apostrophes — the JSON ends at "]'" / ']"'.
      final end = rest.indexOf(']$quote');
      return end < 0 ? null : rest.substring(0, end + 1);
    }
    final end = rest.indexOf(quote);
    return end < 0 ? null : rest.substring(0, end);
  }

  /// A bare URL, or the "[1080p]url,[720p]url" multi-quality form.
  static String? streamUrl(String file) =>
      RegExp(r'''https?://[^\s,\[\]"']+\.m3u8[^\s,\[\]"']*''').firstMatch(file)?.group(0);

  /// [referer] is the embed host's (sent with the stream requests).
  static List<DubSource> parseMovie(String file, {String referer = referer}) {
    if (file.startsWith('[')) {
      return [
        for (final (path, url) in _leaves(file))
          if (!isSubtitlesOnly(path.join(' ')))
            DubSource(name: displayName(path.join(' · ')), streamUrl: url, referer: referer),
      ];
    }
    final url = streamUrl(file);
    return url == null ? const [] : [DubSource(name: displayName(''), streamUrl: url, referer: referer)];
  }

  /// A "Субтитри" folder is the original audio with Ukrainian subtitles — not a dub.
  static bool isSubtitlesOnly(String dub) => RegExp(r'субтитр', caseSensitive: false).hasMatch(dub);

  /// `dub → Сезон N → Серія N → .m3u8` (UAFLIX) or `N сезон → dub → N серія`
  /// (hdvbua); the season folder is optional (→ 1). Subtitle-only folders are
  /// skipped.
  static List<DubEpisodeStream> parsePlaylist(String file) {
    if (!file.startsWith('[')) return const [];
    final result = <DubEpisodeStream>[];
    for (final (path, url) in _leaves(file)) {
      if (path.isEmpty) continue;
      final ep = RegExp(r'(\d+)').firstMatch(path.last);
      if (ep == null) continue;
      var season = 1;
      final dubParts = <String>[];
      for (final part in path.sublist(0, path.length - 1)) {
        final s = RegExp(r'(?:сезон|season)\s*(\d+)|(\d+)\s*(?:сезон|season)', caseSensitive: false).firstMatch(part);
        if (s != null) {
          season = int.parse(s.group(1) ?? s.group(2)!);
        } else {
          dubParts.add(part);
        }
      }
      if (isSubtitlesOnly(dubParts.join(' '))) continue;
      result.add(
        DubEpisodeStream(dub: dubParts.join(' · '), season: season, episode: int.parse(ep.group(1)!), url: url),
      );
    }
    return result;
  }

  /// Flattens `[{title, folder: [...]}, {title, file}]` into (title path, stream URL).
  static List<(List<String>, String)> _leaves(String json) {
    final out = <(List<String>, String)>[];
    void walk(List nodes, List<String> path) {
      for (final node in nodes) {
        if (node is! Map) continue;
        final title = ((node['title'] as String?) ?? '').trim();
        final here = title.isEmpty ? path : [...path, title];
        if (node['folder'] is List) {
          walk(node['folder'] as List, here);
        } else if (node['file'] is String) {
          final url = streamUrl(node['file'] as String);
          if (url != null) out.add((here, url));
        }
      }
    }

    try {
      final root = jsonDecode(json);
      if (root is List) walk(root, const []);
    } catch (_) {}
    return out;
  }

  static String displayName(String dub) => dub.isEmpty ? 'Українська' : 'Українська · $dub';
}
