import 'package:flutter/foundation.dart';

import '../../domain/dub.dart';
import '../network/html_client.dart';
import '../parsers/uaflix_parser.dart';
import '../parsers/uaserials_parser.dart';
import '../parsers/ukrflix_parser.dart';

/// Finds Ukrainian dubs — port of iOS `UkrainianDubRepository`, plus a second
/// source. 1hd only serves the original audio. Sites are tried in order and
/// the first that has the item wins:
///
/// 1. UAFLIX (uafix.net). Some of its sections (documentaries, …) are for
///    members only — guests get HTTP 403 there, so those titles are skipped;
/// 2. UASerials (uaserials.my), which has titles UAFLIX doesn't;
/// 3. UKRFLIX (ukrflix.com) — found through its sitemaps, as its search is
///    behind a Cloudflare challenge.
///
/// Per site: search by the English title → keep results whose heading matches
/// exactly → confirm the year on the details page → read the player embed (a
/// direct `.m3u8` for movies, a JSON playlist for series). Each title is
/// looked up once per session per site.
class DubRepository {
  DubRepository(this._client, {this.sites = DubSite.values});
  final HtmlClient _client;

  /// Tried in this order.
  final List<DubSite> sites;

  static const uaflixHost = 'https://uafix.net';
  static const uaserialsHost = 'https://uaserials.my';
  static const _timeout = Duration(seconds: 8);

  final Map<String, Future<_Catalog>> _catalogs = {};

  /// Dubs for this movie / episode (empty when no site has it).
  Future<List<DubSource>> dubs(WatchPageInfo info) async {
    for (final site in sites) {
      final catalog = await _catalog(site, info);
      final found = catalog.episodePages != null
          ? await _episodePageDubs(catalog.episodePages!, info)
          : _pick(catalog, info);
      if (found.isNotEmpty) return found;
    }
    return const [];
  }

  Future<_Catalog> _catalog(DubSite site, WatchPageInfo info) {
    final key = '${site.name}|${UaflixParser.normalize(info.title)}|${info.year ?? 0}|${info.isEpisode}';
    // Shared by concurrent callers; a failed lookup isn't cached.
    return _catalogs[key] ??= _load(site, info).catchError((Object e) {
      _catalogs.remove(key);
      return const _Catalog.none();
    });
  }

  List<DubSource> _pick(_Catalog catalog, WatchPageInfo info) {
    if (catalog.movie != null) return info.isEpisode ? const [] : catalog.movie!;
    if (catalog.episodes != null && info.isEpisode) {
      final seen = <String>{};
      return [
        for (final e in catalog.episodes!)
          if (e.season == info.season && e.episode == info.episode && seen.add(e.url))
            DubSource(name: UaflixParser.displayName(e.dub), streamUrl: e.url, referer: catalog.referer),
      ];
    }
    return const [];
  }

  Future<_Catalog> _load(DubSite site, WatchPageInfo info) => switch (site) {
    DubSite.uaflix => _loadUaflix(info),
    DubSite.uaserials => _loadUaserials(info),
    DubSite.ukrflix => _loadUkrflix(info),
  };

  // ------------------------------------------------------------------ UAFLIX

  Future<_Catalog> _loadUaflix(WatchPageInfo info) async {
    final wanted = UaflixParser.normalize(info.title);
    if (wanted.isEmpty) return const _Catalog.none();
    // The site's search is literal about punctuation ("Ocean's" ≠ "oceans"):
    // try the title as-is, then the punctuation-free form.
    var candidates = <String>[];
    for (final query in {info.title, wanted}) {
      final url = '$uaflixHost/index.php?do=search&subaction=search&story=${Uri.encodeQueryComponent(query)}';
      final html = await _get(url);
      if (html == null) continue;
      candidates = UaflixParser.searchCandidates(html, wanted);
      if (candidates.isNotEmpty) break;
    }

    for (final href in candidates.take(4)) {
      // Null too for members-only pages (HTTP 403 for guests).
      final page = await _get(href.startsWith('http') ? href : '$uaflixHost$href');
      if (page == null) continue;
      if (!UaflixParser.yearMatches(page, info.year)) continue;
      final embed = UaflixParser.embedUrl(page);
      // Newer shows have no season playlist but one page per episode, each
      // with its own players.
      if (info.isEpisode && !(embed?.contains('/serial/') ?? false) && UaflixParser.hasEpisodePages(page)) {
        final showUrl = href.startsWith('http') ? href : '$uaflixHost$href';
        return _Catalog.episodePages((page: page, url: showUrl));
      }
      // `/serial/<id>` = a season playlist, `/vod/<id>` = one video.
      if (embed == null || embed.contains('/serial/') != info.isEpisode) continue;
      final catalog = await _readEmbed(embed, UaflixParser.referer, info);
      if (catalog != null) return catalog;
    }
    debugPrint(
      '[dub] UAFLIX: no Ukrainian dub for "${info.title}" (${candidates.length} title matches, '
      'members-only pages are skipped)',
    );
    return const _Catalog.none();
  }

  final Map<String, Future<List<DubSource>>> _episodePageCache = {};

  /// A per-episode UAFLIX show: that episode's page → its dub players
  /// (subtitle-only players skipped) → one source per player.
  Future<List<DubSource>> _episodePageDubs(({String page, String url}) show, WatchPageInfo info) {
    final url = UaflixParser.episodePageUrl(show.page, show.url, info.season!, info.episode!);
    Future<List<DubSource>> load() async {
      final page = await _get(url);
      if (page == null) return const [];
      final out = <DubSource>[];
      for (final embed in UaflixParser.dubEmbeds(page)) {
        final html = await _get(embed, referer: UaflixParser.referer);
        final file = html == null ? null : UaflixParser.fileValue(html);
        if (file != null) out.addAll(UaflixParser.parseMovie(file));
      }
      if (out.isEmpty) debugPrint('[dub] UAFLIX: no player on $url');
      return out;
    }

    return _episodePageCache[url] ??= load().then((r) {
      if (r.isEmpty) _episodePageCache.remove(url); // retry next time
      return r;
    });
  }

  // --------------------------------------------------------------- UASerials

  Future<_Catalog> _loadUaserials(WatchPageInfo info) async {
    final wanted = UaflixParser.normalize(info.title);
    if (wanted.isEmpty) return const _Catalog.none();
    // Its search finds nothing if any word is shorter than 4 letters ("The
    // Punisher" → nothing, "Punisher" → it), so search by the longer words
    // and let the exact title match filter. All-short titles ("You") can't
    // be searched there at all.
    final query = wanted.split(' ').where((w) => w.length >= 4).join(' ');
    if (query.isEmpty) {
      debugPrint('[dub] UASerials: "${info.title}" is too short for its search');
      return const _Catalog.none();
    }
    final searchUrl = '$uaserialsHost/index.php?do=search&subaction=search&story=${Uri.encodeQueryComponent(query)}';
    final html = await _get(searchUrl);
    final candidates = html == null ? const <String>[] : UaserialsParser.searchCandidates(html, wanted);

    // A show is listed whole and again per season: merge what they have.
    final movie = <DubSource>[];
    final episodes = <DubEpisodeStream>[];
    for (final href in candidates.take(4)) {
      final page = await _get(href.startsWith('http') ? href : '$uaserialsHost$href');
      if (page == null || !UaserialsParser.yearMatches(page, info.year)) continue;
      final embed = UaserialsParser.embedUrl(page);
      if (embed == null) continue;
      final catalog = await _readEmbed(embed, UaserialsParser.referer, info);
      movie.addAll(catalog?.movie ?? const []);
      episodes.addAll(catalog?.episodes ?? const []);
      // Movies: the first match is the film; shows: its whole-show page has every season.
      if (!info.isEpisode && movie.isNotEmpty) break;
    }
    if (movie.isNotEmpty) return _Catalog.movie(movie, UaserialsParser.referer);
    if (episodes.isNotEmpty) return _Catalog.show(episodes, UaserialsParser.referer);
    debugPrint('[dub] UASerials: no Ukrainian dub for "${info.title}" (${candidates.length} title matches)');
    return const _Catalog.none();
  }

  // ----------------------------------------------------------------- UKRFLIX

  static const ukrflixHost = 'https://ukrflix.com';

  /// slug → title pages, from the sitemaps (~29k titles, a few MB): loaded
  /// once per session, only when the other sites had nothing.
  Future<Map<String, List<String>>>? _ukrflixIndex;

  Future<Map<String, List<String>>> _ukrflixSlugs() => _ukrflixIndex ??=
      () async {
        final index = await _get('$ukrflixHost/sitemap.xml', timeout: _sitemapTimeout);
        if (index == null) throw StateError('no sitemap');
        final parts = await Future.wait([
          for (final url in UkrflixParser.titleSitemaps(index)) _get(url, timeout: _sitemapTimeout),
        ]);
        if (parts.any((p) => p == null)) throw StateError('sitemap part failed');
        return UkrflixParser.indexBySlug(parts.expand((xml) => UkrflixParser.locs(xml!)));
      }().catchError((Object e) {
        _ukrflixIndex = null; // try again next time
        throw e;
      });

  static const _sitemapTimeout = Duration(seconds: 30);

  Future<_Catalog> _loadUkrflix(WatchPageInfo info) async {
    final wanted = UkrflixParser.slugs(info.title);
    if (wanted.isEmpty) return const _Catalog.none();
    final index = await _ukrflixSlugs();
    final candidates = {
      for (final slug in wanted) ...[...?index[slug], if (info.year != null) ...?index['$slug-${info.year}']],
    }.toList();
    for (final url in candidates.take(4)) {
      final page = await _get(url);
      if (page == null || !UkrflixParser.yearMatches(page, info.year)) continue;
      final embed = UkrflixParser.embedUrl(page);
      // `/serial/<id>` = a show's playlist, `/vod/<id>` = one video.
      if (embed == null || embed.contains('/serial/') != info.isEpisode) continue;
      final catalog = await _readEmbed(embed, UkrflixParser.referer, info);
      if (catalog != null) return catalog;
    }
    debugPrint('[dub] UKRFLIX: no Ukrainian dub for "${info.title}" (${candidates.length} slug matches)');
    return const _Catalog.none();
  }

  // ------------------------------------------------------------------ shared

  /// The PlayerJS embed's `file:` → a movie's sources or a show's playlist.
  Future<_Catalog?> _readEmbed(String embed, String referer, WatchPageInfo info) async {
    final embedHtml = await _get(embed, referer: referer);
    final file = embedHtml == null ? null : UaflixParser.fileValue(embedHtml);
    if (file == null) return null;
    if (info.isEpisode) {
      final episodes = UaflixParser.parsePlaylist(file);
      return episodes.isEmpty ? null : _Catalog.show(episodes, referer);
    }
    if (_looksLikeSeries(file)) return null;
    final sources = UaflixParser.parseMovie(file, referer: referer);
    return sources.isEmpty ? null : _Catalog.movie(sources, referer);
  }

  /// A playlist with season / episode folders is a show, not a movie with
  /// several dubs.
  static bool _looksLikeSeries(String file) =>
      RegExp(r'"title"\s*:\s*"[^"]*(сезон|серія|season|episode)', caseSensitive: false).hasMatch(file);

  Future<String?> _get(String url, {String? referer, Duration timeout = _timeout}) async {
    try {
      return await _client.get(url, referer: referer, timeout: timeout);
    } catch (_) {
      return null;
    }
  }
}

/// Where Ukrainian dubs are looked up.
enum DubSite { uaflix, uaserials, ukrflix }

class _Catalog {
  final List<DubSource>? movie;
  final List<DubEpisodeStream>? episodes;

  /// The embed host the streams want as Referer / Origin.
  final String referer;

  /// UAFLIX show with one page per episode: its page + URL (episodes are
  /// fetched on demand).
  final ({String page, String url})? episodePages;
  const _Catalog.movie(List<DubSource> this.movie, this.referer) : episodes = null, episodePages = null;
  const _Catalog.show(List<DubEpisodeStream> this.episodes, this.referer) : movie = null, episodePages = null;
  const _Catalog.episodePages(({String page, String url}) this.episodePages)
    : movie = null,
      episodes = null,
      referer = UaflixParser.referer;
  const _Catalog.none() : movie = null, episodes = null, episodePages = null, referer = '';
}
