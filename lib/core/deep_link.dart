import 'site_domain.dart';

/// Share links + incoming deep links (port of the iOS app's `DeepLink`).
///
/// The site (`1hd.*`) isn't ours, so its URLs can never be Universal Links /
/// App Links (the OS only opens an app for a domain that vouches for it).
/// Shared links therefore go through our own Firebase Hosting domain, which
/// mirrors the site's paths:
///
///     https://1hd.one/movie/dune-123/   →   https://hd-movies-df708.web.app/movie/dune-123/
///
/// With the app installed, tapping that opens the app. Without it, the hosted
/// page forwards to the same path on the website. The `onehd://` scheme is
/// the fallback the hosted page's "Open in app" button uses.
abstract final class DeepLink {
  static const shareHosts = ['hd-movies-df708.web.app', 'hd-movies-df708.firebaseapp.com'];
  static const scheme = 'onehd';

  /// Path prefixes of shareable content pages (movie details / show details).
  static const _contentPrefixes = ['movie', 'series'];

  static final _slug = RegExp(r'^[\p{L}\p{N}_-]+$', unicode: true);

  /// Link to share for a movie / show details URL. Null for anything that
  /// isn't a content page.
  static Uri? shareUrl(String detailsUrl) {
    final path = _contentPath(SiteDomain.absolute(detailsUrl));
    return path == null ? null : Uri.parse('https://${shareHosts.first}$path');
  }

  /// Live-host details URL for an incoming link, or null if it isn't one of
  /// ours. Accepts share-host links, `onehd://movie/<slug>/` (and
  /// `onehd://open?url=…`), and plain site URLs on any known site host.
  static String? detailsUrl(Uri url) {
    String? path;
    if (url.scheme.toLowerCase() == scheme) {
      final raw = url.host == 'open' ? url.queryParameters['url'] : null;
      // onehd://movie/dune-123/  →  host "movie", path "/dune-123/"
      path = raw != null ? _contentPath(raw) : _contentPath('/${url.host}${url.path}');
    } else if (url.host.isNotEmpty &&
        (shareHosts.contains(url.host.toLowerCase()) || SiteDomain.isSiteHost(url.host))) {
      path = _contentPath(url.toString());
    }
    return path == null ? null : SiteDomain.absolute(path);
  }

  /// Normalised content path ("/movie/slug/", "/series/slug/") of a URL or
  /// path. Episode links (`/series/<slug>/<s>-<e>/`) collapse to the show.
  static String? _contentPath(String urlOrPath) {
    final rawPath = urlOrPath.startsWith('/') ? urlOrPath : (Uri.tryParse(urlOrPath)?.path ?? '');
    final parts = rawPath.split('/').where((p) => p.isNotEmpty).toList();
    if (parts.length < 2 || !_contentPrefixes.contains(parts[0])) return null;
    final String slug;
    try {
      slug = Uri.decodeComponent(parts[1]);
    } catch (_) {
      return null;
    }
    if (!_slug.hasMatch(slug)) return null;
    return '/${parts[0]}/$slug/';
  }
}
