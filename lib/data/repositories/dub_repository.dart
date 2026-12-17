import 'package:flutter/foundation.dart';

import '../../domain/dub.dart';
import '../network/html_client.dart';
import '../parsers/uaflix_parser.dart';

/// Finds Ukrainian dubs on UAFLIX (uafix.net) — port of iOS
/// `UkrainianDubRepository`. 1hd only serves the original audio. Flow: search
/// by the English title → keep results whose heading matches exactly → confirm
/// the year on the details page → read the player embed (a direct `.m3u8` for
/// movies, a JSON playlist for series). Each title is looked up once per session.
class DubRepository {
  DubRepository(this._client);
  final HtmlClient _client;

  static const siteHost = 'https://uafix.net';
  static const _timeout = Duration(seconds: 8);

  final Map<String, Future<_Catalog>> _catalogs = {};

  /// Dubs for this movie / episode (empty when UAFLIX doesn't have it).
  Future<List<DubSource>> dubs(WatchPageInfo info) async {
    final key = '${UaflixParser.normalize(info.title)}|${info.year ?? 0}|${info.isEpisode}';
    // Shared by concurrent callers; a failed lookup isn't cached.
    final catalog = await (_catalogs[key] ??= _load(info).catchError((Object e) {
      _catalogs.remove(key);
      return const _Catalog.none();
    }));
    if (catalog.movie != null) return info.isEpisode ? const [] : catalog.movie!;
    if (catalog.episodes != null && info.isEpisode) {
      return [
        for (final e in catalog.episodes!)
          if (e.season == info.season && e.episode == info.episode)
            DubSource(name: UaflixParser.displayName(e.dub), streamUrl: e.url, referer: UaflixParser.referer),
      ];
    }
    return const [];
  }

  Future<_Catalog> _load(WatchPageInfo info) async {
    final wanted = UaflixParser.normalize(info.title);
    if (wanted.isEmpty) return const _Catalog.none();
    // The site's search is literal about punctuation ("Ocean's" ≠ "oceans"):
    // try the title as-is, then the punctuation-free form.
    var candidates = <String>[];
    for (final query in {info.title, wanted}) {
      final url = '$siteHost/index.php?do=search&subaction=search&story=${Uri.encodeQueryComponent(query)}';
      final html = await _get(url);
      if (html == null) continue;
      candidates = UaflixParser.searchCandidates(html, wanted);
      if (candidates.isNotEmpty) break;
    }

    for (final href in candidates.take(4)) {
      final page = await _get(href.startsWith('http') ? href : '$siteHost$href');
      if (page == null || !UaflixParser.yearMatches(page, info.year)) continue;
      final embed = UaflixParser.embedUrl(page);
      // `/serial/<id>` = a season playlist, `/vod/<id>` = one video.
      if (embed == null || embed.contains('/serial/') != info.isEpisode) continue;
      final embedHtml = await _get(embed, referer: UaflixParser.referer);
      final file = embedHtml == null ? null : UaflixParser.fileValue(embedHtml);
      if (file == null) continue;
      if (info.isEpisode) {
        final episodes = UaflixParser.parsePlaylist(file);
        if (episodes.isNotEmpty) return _Catalog.show(episodes);
      } else {
        final sources = UaflixParser.parseMovie(file);
        if (sources.isNotEmpty) return _Catalog.movie(sources);
      }
    }
    debugPrint('[dub] no Ukrainian dub for "${info.title}" (${candidates.length} title matches)');
    return const _Catalog.none();
  }

  Future<String?> _get(String url, {String? referer}) async {
    try {
      return await _client.get(url, referer: referer, timeout: _timeout);
    } catch (_) {
      return null;
    }
  }
}

class _Catalog {
  final List<DubSource>? movie;
  final List<DubEpisodeStream>? episodes;
  const _Catalog.movie(List<DubSource> this.movie) : episodes = null;
  const _Catalog.show(List<DubEpisodeStream> this.episodes) : movie = null;
  const _Catalog.none()
      : movie = null,
        episodes = null;
}
