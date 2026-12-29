import 'site_domain.dart';

abstract final class DeepLink {
  static const shareHosts = ['hd-movies-df708.web.app', 'hd-movies-df708.firebaseapp.com'];
  static const scheme = 'onehd';

  static const _contentPrefixes = ['movie', 'series'];

  static final _slug = RegExp(r'^[\p{L}\p{N}_-]+$', unicode: true);

  static Uri? shareUrl(String detailsUrl) {
    final path = _contentPath(SiteDomain.absolute(detailsUrl));
    return path == null ? null : Uri.parse('https://${shareHosts.first}$path');
  }

  static String? detailsUrl(Uri url) {
    String? path;
    if (url.scheme.toLowerCase() == scheme) {
      final raw = url.host == 'open' ? url.queryParameters['url'] : null;
      path = raw != null ? _contentPath(raw) : _contentPath('/${url.host}${url.path}');
    } else if (url.host.isNotEmpty &&
        (shareHosts.contains(url.host.toLowerCase()) || SiteDomain.isSiteHost(url.host))) {
      path = _contentPath(url.toString());
    }
    return path == null ? null : SiteDomain.absolute(path);
  }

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
