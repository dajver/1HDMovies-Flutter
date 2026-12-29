import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Shared scraping constants.
class Config {
  static const userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/89.0.4389.82 Safari/537.36';
}

/// Resolves — and remembers — the domain the site is currently served from.
/// Port of the iOS `SiteDomain`.
///
/// The site hops TLD every so often (`1hd.art` → `1hd.one` → …), which would
/// otherwise break every scraper at once:
/// - **No probing on the happy path**: the resolved host is cached; only a
///   failed request re-probes ([rediscover]).
/// - **Probing** asks every candidate at once and adopts the one highest in
///   preference order, stopping as soon as the top one answers. A page only
///   counts if it has real site markup (dead domains are often parked on a
///   placeholder that answers 200).
/// - Redirects are followed and the **final** host adopted, so an abandoned
///   domain 301-ing to a brand-new name teaches us a host not in the list.
/// - **A fallback is never sticky**: [returnToPreferredIfNeeded] moves back to
///   a better-ranked host once it serves again (a mirror answers fine, so no
///   request would ever fail and trigger a re-probe — but it has an older
///   catalogue and different stream servers).
class SiteDomain {
  static const candidateHosts = [
    '1hd.one',
    '1hd.art',
    '1hd.cc',
    '1hd.to',
    '1hd.co',
    '1hd.com',
    '1hd.net',
    '1hd.io',
    '1hd.me',
    '1hd.tv',
    '1hd.la',
    '1hd.lat',
    '1hd.pro',
    '1hd.site',
    '1hd.top',
    '1hd.watch',
    '1hd.movie',
    '1hd.stream',
    '1hd.vip',
    '1hd.ru',
    '1hd.in',
    '1hd.sx',
    '1hd.gg',
  ];

  static const preferredRecheckInterval = Duration(hours: 6);
  static const _hostKey = 'site.resolvedHost';
  static const _knownKey = 'site.knownHosts';
  static const _lastPreferredCheckKey = 'site.lastPreferredCheck';

  static SharedPreferences? _prefs;
  static String _host = candidateHosts.first;
  static Set<String> _known = {...candidateHosts};
  static Future<bool>? _inFlight;

  /// Probes one host: the host that actually served real site markup (after
  /// redirects), or null if dead / parked. Replaceable in tests.
  @visibleForTesting
  static Future<String?> Function(String host) probeHost = _probe;

  static String get host => _host;
  static String get baseUrl => 'https://$_host';

  /// Every host the site has been seen on (for recognising old saved links).
  static Set<String> get knownHosts => Set.unmodifiable(_known);

  static Future<void> init() async {
    final prefs = _prefs = await SharedPreferences.getInstance();
    _host = prefs.getString(_hostKey) ?? candidateHosts.first;
    _known = {...candidateHosts, ...?prefs.getStringList(_knownKey), _host};
  }

  static String normalized(String h) {
    final lower = h.toLowerCase();
    return lower.startsWith('www.') ? lower.substring(4) : lower;
  }

  /// Any host we've seen the site on, plus anything shaped like `1hd.*`.
  static bool isSiteHost(String h) {
    final bare = normalized(h);
    return _known.contains(bare) || bare.startsWith('1hd.') || bare.contains('.1hd.');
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

  /// Hosts in preference order. A host learned from a redirect isn't in the
  /// list and is the newest thing we know about the site, so it outranks it.
  /// The *current* host gets no bonus for being current (that made fallbacks
  /// permanent on iOS).
  static List<String> get preferenceOrder =>
      candidateHosts.contains(_host) ? candidateHosts : [_host, ...candidateHosts];

  /// Re-probes everything (after a failed site request). Concurrent callers
  /// share one run. Returns whether any live host was found.
  static Future<bool> rediscover() => _run(() => _probeAll(preferenceOrder));

  /// Moves back to a better-ranked host once one is serving again; probes only
  /// the hosts ranked above the current one, at most every 6 h. Free when
  /// already on the preferred host. Returns whether the host changed.
  static Future<bool> returnToPreferredIfNeeded() async {
    final running = _inFlight;
    if (running != null) {
      await running;
      return false;
    }
    final order = preferenceOrder;
    final rank = order.indexOf(_host);
    if (rank <= 0) return false;
    final now = DateTime.now().millisecondsSinceEpoch;
    final last = _prefs?.getInt(_lastPreferredCheckKey) ?? 0;
    if (now - last < preferredRecheckInterval.inMilliseconds) return false;
    await _prefs?.setInt(_lastPreferredCheckKey, now);
    final before = _host;
    await _run(() => _probeAll(order.sublist(0, rank)));
    return _host != before;
  }

  static Future<bool> _run(Future<bool> Function() op) => _inFlight ??= op().whenComplete(() => _inFlight = null);

  /// Probes [ordered] (most preferred first) concurrently and adopts the best
  /// that answers; stops waiting once the top-ranked one has answered.
  static Future<bool> _probeAll(List<String> ordered) async {
    final done = Completer<String?>();
    var bestIndex = -1;
    String? bestHost;
    var pending = ordered.length;
    for (var i = 0; i < ordered.length; i++) {
      final index = i;
      probeHost(ordered[i])
          .then((landed) {
            if (landed != null && (bestIndex < 0 || index < bestIndex)) {
              bestIndex = index;
              bestHost = landed;
            }
          })
          .whenComplete(() {
            pending--;
            // Nothing can outrank the preferred host — don't wait on dead ones.
            if (!done.isCompleted && (bestIndex == 0 || pending == 0)) done.complete(bestHost);
          });
    }
    if (ordered.isEmpty) return false;
    final winner = await done.future;
    if (winner == null) {
      debugPrint('[site] no live domain among ${ordered.length} candidates');
      return false;
    }
    await _adopt(winner);
    return true;
  }

  static Future<void> _adopt(String newHost) async {
    if (newHost != _host) debugPrint('[site] domain moved $_host -> $newHost');
    _host = newHost;
    _known.add(newHost);
    await _prefs?.setString(_hostKey, newHost);
    await _prefs?.setStringList(_knownKey, _known.toList());
  }

  /// Follows redirects by hand so we learn where we *landed*.
  static Future<String?> _probe(String candidate) async {
    final client = http.Client();
    try {
      var uri = Uri.parse('https://$candidate/home');
      for (var hop = 0; hop < 5; hop++) {
        final req = http.Request('GET', uri)
          ..followRedirects = false
          ..headers['User-Agent'] = Config.userAgent;
        final res = await client.send(req).timeout(const Duration(seconds: 8));
        if (res.isRedirect || (res.statusCode >= 300 && res.statusCode < 400)) {
          final location = res.headers['location'];
          await res.stream.drain<void>();
          if (location == null) return null;
          uri = uri.resolve(location);
          continue;
        }
        if (res.statusCode != 200) return null;
        final html = utf8.decode(await res.stream.toBytes().timeout(const Duration(seconds: 8)), allowMalformed: true);
        // Parked domains often answer 200 — only accept real site markup.
        if (!(html.contains('swiper-slide') && html.contains('/movie/'))) return null;
        return normalized(uri.host);
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  /// Test hook: set the current host / known hosts without SharedPreferences.
  @visibleForTesting
  static void debugReset({String host = '1hd.one', Set<String> known = const {}}) {
    _host = host;
    _known = {...candidateHosts, ...known, host};
    _inFlight = null;
  }
}
