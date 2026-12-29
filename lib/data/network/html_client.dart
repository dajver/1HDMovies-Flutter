import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/site_domain.dart';

/// Fetches HTML with the spoofed desktop UA.
///
/// A failure on a *site* URL is treated as a possible domain move: the
/// candidate TLDs are re-probed once and the request retried against the live
/// host. Embed / CDN URLs fail through untouched.
class HtmlClient {
  HtmlClient([http.Client? client]) : _client = client ?? http.Client();

  final http.Client _client;

  Future<String> get(String url, {String? referer, Duration timeout = const Duration(seconds: 20)}) async {
    try {
      return await _fetch(SiteDomain.live(url), referer, timeout);
    } catch (_) {
      if (!SiteDomain.isSiteUrl(url)) rethrow;
      if (!await SiteDomain.rediscover()) rethrow;
      return _fetch(SiteDomain.live(url), referer, timeout);
    }
  }

  Future<String> _fetch(String url, String? referer, Duration timeout) async {
    final res = await _client
        .get(
          Uri.parse(url),
          headers: {
            'User-Agent': Config.userAgent,
            'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
            'Accept-Language': 'en-US,en;q=0.5',
            'Referer': ?referer,
          },
        )
        .timeout(timeout);
    if (res.statusCode != 200) {
      throw http.ClientException('HTTP ${res.statusCode}', Uri.parse(url));
    }
    return utf8.decode(res.bodyBytes, allowMalformed: true);
  }

  void close() => _client.close();
}
