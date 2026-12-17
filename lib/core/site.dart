import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Shared scraping constants.
class Config {
  static const userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/89.0.4389.82 Safari/537.36';
}

/// Resolves — and remembers — the domain the site is currently served from.
///
/// The site hops TLD every so often (`1hd.art` → `1hd.one` → …). The resolved
/// host is cached, and only a failed request triggers a re-probe of the
/// candidate list (same approach as the iOS app's `SiteDomain`).
class SiteDomain {
  static const candidateHosts = [
    '1hd.one', '1hd.art', '1hd.cc', '1hd.to', '1hd.co', '1hd.com',
    '1hd.net', '1hd.io', '1hd.me', '1hd.tv', '1hd.la', '1hd.lat',
    '1hd.pro', '1hd.site', '1hd.top', '1hd.watch', '1hd.movie',
    '1hd.stream', '1hd.vip', '1hd.ru', '1hd.in', '1hd.sx', '1hd.gg',
  ];

  static const _hostKey = 'site.resolvedHost';
  static String _host = candidateHosts.first;
  static Future<bool>? _inFlight;

  static String get host => _host;
  static String get baseUrl => 'https://$_host';

  static Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _host = prefs.getString(_hostKey) ?? candidateHosts.first;
  }

  static String normalized(String h) {
    final lower = h.toLowerCase();
    return lower.startsWith('www.') ? lower.substring(4) : lower;
  }

  static bool isSiteHost(String h) {
    final bare = normalized(h);
    return bare.startsWith('1hd.') || bare.contains('.1hd.');
  }

  static bool isSiteUrl(String url) {
    final uri = Uri.tryParse(url);
    return uri != null && uri.host.isNotEmpty && isSiteHost(uri.host);
  }

  /// Points a site URL at the live host; other URLs are returned untouched.
  static String live(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty || !isSiteHost(uri.host) || uri.host == _host) {
      return url;
    }
    return uri.replace(scheme: 'https', host: _host).toString();
  }

  /// Absolute, live URL for a scraped href (absolute or relative).
  static String absolute(String hrefOrUrl) {
    if (hrefOrUrl.startsWith('http')) return live(hrefOrUrl);
    final path = hrefOrUrl.startsWith('/') ? hrefOrUrl : '/$hrefOrUrl';
    return '$baseUrl$path';
  }

  /// Re-probes all candidate hosts concurrently and adopts the most preferred
  /// one serving parsable markup. Concurrent callers share one probe run.
  static Future<bool> rediscover() {
    return _inFlight ??= _probeAll().whenComplete(() => _inFlight = null);
  }

  static Future<bool> _probeAll() async {
    final results = await Future.wait(candidateHosts.map(_probe));
    for (var i = 0; i < candidateHosts.length; i++) {
      if (results[i]) {
        _host = candidateHosts[i];
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_hostKey, _host);
        return true;
      }
    }
    return false;
  }

  static Future<bool> _probe(String candidate) async {
    try {
      final res = await http.get(
        Uri.parse('https://$candidate/home'),
        headers: {'User-Agent': Config.userAgent},
      ).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return false;
      final html = utf8.decode(res.bodyBytes, allowMalformed: true);
      // Parked domains often answer 200 — only accept real site markup.
      return html.contains('swiper-slide') && html.contains('/movie/');
    } catch (_) {
      return false;
    }
  }
}

/// Plain GET client with the spoofed UA and domain self-healing.
class Api {
  static final _client = http.Client();

  static Future<String> get(String url) async {
    try {
      return await _fetch(SiteDomain.live(url));
    } catch (_) {
      if (!SiteDomain.isSiteUrl(url)) rethrow;
      if (!await SiteDomain.rediscover()) rethrow;
      return _fetch(SiteDomain.live(url));
    }
  }

  static Future<String> _fetch(String url) async {
    final res = await _client.get(Uri.parse(url), headers: {
      'User-Agent': Config.userAgent,
      'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
      'Accept-Language': 'en-US,en;q=0.5',
    }).timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) {
      throw http.ClientException('HTTP ${res.statusCode}', Uri.parse(url));
    }
    return utf8.decode(res.bodyBytes, allowMalformed: true);
  }
}
