import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../core/site.dart';
import '../data/scraper.dart';
import '../data/storage.dart';
import '../models/models.dart';
import '../ui/ios_style.dart';

enum _Phase { loadingServers, detecting, playing, failed }

/// Plays a movie or an episode.
///
/// Flow (same as the iOS app): fetch the watch page's server list → load the
/// server's embed page in a tiny hidden WebView with an injected script that
/// reports every `.m3u8` / subtitle URL the page requests → play the detected
/// stream natively with media_kit (libmpv on desktop, ExoPlayer/AVPlayer-like
/// backends on mobile), passing the embed page as Referer/Origin.
class PlayerScreen extends StatefulWidget {
  final String title;
  final String watchUrl;
  final List<Episode> episodes;
  final int episodeIndex;

  const PlayerScreen({
    super.key,
    required this.title,
    required this.watchUrl,
    this.episodes = const [],
    this.episodeIndex = 0,
  });

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  late int _episodeIndex = widget.episodeIndex;
  late String _contentLink = widget.watchUrl;

  _Phase _phase = _Phase.loadingServers;
  String _status = 'Loading…';
  List<ServerOption> _servers = [];
  int _serverIndex = 0;
  final Set<int> _failedServers = {};

  // Stream detection state — reset for every detector instance.
  int _detectorKey = 0;
  final List<String> _streams = [];
  final Map<String, SubtitleInfo> _subtitles = {};
  String? _pageUrl;
  Timer? _debounce;
  Timer? _timeout;

  // Playback.
  Player? _player;
  VideoController? _video;
  final List<StreamSubscription> _subs = [];
  Timer? _progressTimer;
  List<SubtitleInfo> _subtitleTracks = [];
  SubtitleInfo? _activeSubtitle;

  bool get _isShow => widget.episodes.isNotEmpty;
  String get _label => _isShow ? '${widget.title} — ${widget.episodes[_episodeIndex].label}' : widget.title;

  @override
  void initState() {
    super.initState();
    if (!kIsWeb && (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.android)) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    }
    _loadContent();
  }

  @override
  void dispose() {
    _cancelDetection();
    _disposePlayer();
    if (!kIsWeb && (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.android)) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    super.dispose();
  }

  // ------------------------------------------------------------------ flow

  Future<void> _loadContent() async {
    final link = _contentLink;
    _cancelDetection();
    await _disposePlayer();
    setState(() {
      _phase = _Phase.loadingServers;
      _status = 'Loading servers…';
      _servers = [];
      _failedServers.clear();
    });
    try {
      final servers = await Scraper.servers(link);
      if (!mounted || link != _contentLink) return;
      if (servers.isEmpty) {
        setState(() {
          _phase = _Phase.failed;
          _status = 'No streaming servers found for this title.';
        });
        return;
      }
      _servers = servers;
      _startServer(0);
    } catch (_) {
      if (!mounted || link != _contentLink) return;
      setState(() {
        _phase = _Phase.failed;
        _status = 'Could not load the watch page.';
      });
    }
  }

  void _startServer(int index) {
    _cancelDetection();
    _disposePlayer();
    _streams.clear();
    _subtitles.clear();
    _pageUrl = null;
    setState(() {
      _serverIndex = index;
      _detectorKey++;
      _phase = _Phase.detecting;
      _status = 'Finding stream on ${_servers[index].name}…';
    });
    _timeout = Timer(const Duration(seconds: 25), () => _serverFailed('Timed out'));
  }

  /// Moves on to the next untried server, or shows the server picker.
  void _serverFailed(String reason) {
    if (!mounted) return;
    debugPrint('[detector] server ${_servers.isEmpty ? '-' : _servers[_serverIndex].name} failed: $reason');
    _failedServers.add(_serverIndex);
    for (var i = 0; i < _servers.length; i++) {
      if (!_failedServers.contains(i)) {
        _startServer(i);
        return;
      }
    }
    _cancelDetection();
    _disposePlayer();
    setState(() {
      _phase = _Phase.failed;
      _status = 'No playable stream found ($reason). Try another server.';
    });
  }

  void _cancelDetection() {
    _debounce?.cancel();
    _timeout?.cancel();
  }

  void _onCandidateUrl(String? url) {
    if (url == null || _phase != _Phase.detecting) return;
    final lower = url.toLowerCase();
    if (lower.contains('.m3u8')) {
      debugPrint('[detector] stream candidate: $url');
      if (!_streams.contains(url)) _streams.add(url);
      // Give the page a moment to also expose its subtitle tracks.
      _debounce ??= Timer(const Duration(seconds: 3), _onStreamSettled);
    } else if (lower.contains('.vtt') || lower.contains('.srt')) {
      _subtitles.putIfAbsent(url, () => SubtitleInfo(url, '', ''));
    }
  }

  void _onJsMessage(dynamic raw) {
    try {
      final msg = raw is String ? jsonDecode(raw) : raw;
      final type = msg['type'];
      final url = msg['url'] as String?;
      if (url == null || url.isEmpty) return;
      if (type == 'stream') {
        _onCandidateUrl(url);
      } else if (type == 'subtitle') {
        final label = (msg['label'] ?? '') as String;
        final lang = (msg['lang'] ?? '') as String;
        final existing = _subtitles[url];
        if (existing == null || existing.label.isEmpty) {
          _subtitles[url] = SubtitleInfo(url, label.isNotEmpty ? label : lang, lang);
        }
      }
    } catch (_) {}
  }

  void _onStreamSettled() {
    _debounce = null;
    if (!mounted || _phase != _Phase.detecting || _streams.isEmpty) return;
    _cancelDetection();
    final referer = _pageUrl ?? _servers[_serverIndex].embedUrl;
    debugPrint('[detector] playing ${_streams.first} referer=$referer subs=${_subtitles.length}');
    _startPlayback(_streams.first, referer, _subtitles.values.toList());
  }

  Future<void> _startPlayback(String streamUrl, String referer, List<SubtitleInfo> subtitles) async {
    final refUri = Uri.parse(referer);
    final origin = '${refUri.scheme}://${refUri.host}';
    final player = Player();
    final video = VideoController(player);
    final link = _contentLink;

    setState(() {
      _player = player;
      _video = video;
      _phase = _Phase.playing;
      _subtitleTracks = _labelled(subtitles);
      _activeSubtitle = null;
    });

    var resumed = false;
    final resumeAt = ProgressStore.instance.position(link);
    _subs.add(player.stream.duration.listen((d) {
      if (!resumed && d > Duration.zero) {
        resumed = true;
        debugPrint('[player] duration $d');
        if (resumeAt != null && resumeAt < d - const Duration(seconds: 30)) player.seek(resumeAt);
      }
    }));
    _subs.add(player.stream.error.listen((e) {
      debugPrint('[player] error: $e');
      // Errors before playback starts mean the stream is unusable.
      if (player.state.position == Duration.zero && mounted && _player == player) {
        _serverFailed('player error');
      }
    }));
    // Mark the episode / movie watched after 5 minutes of playback (iOS rule).
    _subs.add(player.stream.position.listen((pos) {
      if (pos >= WatchedStore.threshold) WatchedStore.instance.markWatched(link);
    }));
    _subs.add(player.stream.completed.listen((done) {
      if (done && _isShow && _episodeIndex < widget.episodes.length - 1 && mounted) {
        _goToEpisode(_episodeIndex + 1);
      }
    }));
    _progressTimer = Timer.periodic(const Duration(seconds: 10), (_) => _saveProgress());

    await player.open(Media(streamUrl, httpHeaders: {
      'Referer': referer,
      'Origin': origin,
      'User-Agent': Config.userAgent,
    }));
  }

  List<SubtitleInfo> _labelled(List<SubtitleInfo> subs) {
    return [
      for (var i = 0; i < subs.length; i++)
        SubtitleInfo(subs[i].url, subs[i].label.isNotEmpty ? subs[i].label : 'Track ${i + 1}', subs[i].language),
    ];
  }

  void _saveProgress() {
    final p = _player;
    if (p == null) return;
    final pos = p.state.position;
    final total = p.state.duration;
    if (total > Duration.zero) ProgressStore.instance.save(_contentLink, pos, total);
  }

  Future<void> _disposePlayer() async {
    _saveProgress();
    _progressTimer?.cancel();
    _progressTimer = null;
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    final p = _player;
    _player = null;
    _video = null;
    await p?.dispose();
  }

  void _goToEpisode(int index) {
    if (index < 0 || index >= widget.episodes.length) return;
    _saveProgress();
    setState(() {
      _episodeIndex = index;
      _contentLink = widget.episodes[index].link;
    });
    _loadContent();
  }

  Future<void> _selectSubtitle(SubtitleInfo? s) async {
    setState(() => _activeSubtitle = s);
    await _player?.setSubtitleTrack(
      s == null ? SubtitleTrack.no() : SubtitleTrack.uri(s.url, title: s.label, language: s.language),
    );
  }

  // -------------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          if (_phase == _Phase.detecting)
            Positioned(left: 0, top: 0, width: 2, height: 2, child: _buildDetector()),
          if (_phase == _Phase.playing && _video != null)
            Positioned.fill(child: _buildVideo())
          else
            Positioned.fill(child: _buildOverlay()),
        ],
      ),
    );
  }

  Widget _buildVideo() {
    final topBar = <Widget>[
      IconButton(
        icon: const Icon(Icons.arrow_back, color: Colors.white),
        onPressed: () => Navigator.of(context).maybePop(),
      ),
      Expanded(
        child: Text(_label,
            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 16)),
      ),
      ..._actions(),
    ];
    final mobile = MaterialVideoControlsThemeData(topButtonBar: topBar, seekGesture: true);
    final desktop = MaterialDesktopVideoControlsThemeData(topButtonBar: topBar);
    return MaterialVideoControlsTheme(
      normal: mobile,
      fullscreen: mobile,
      child: MaterialDesktopVideoControlsTheme(
        normal: desktop,
        fullscreen: desktop,
        child: Video(controller: _video!, controls: AdaptiveVideoControls),
      ),
    );
  }

  List<Widget> _actions() {
    return [
      if (_isShow)
        IconButton(
          tooltip: 'Previous episode',
          icon: const Icon(Icons.skip_previous, color: Colors.white),
          onPressed: _episodeIndex > 0 ? () => _goToEpisode(_episodeIndex - 1) : null,
        ),
      if (_isShow)
        IconButton(
          tooltip: 'Next episode',
          icon: const Icon(Icons.skip_next, color: Colors.white),
          onPressed: _episodeIndex < widget.episodes.length - 1 ? () => _goToEpisode(_episodeIndex + 1) : null,
        ),
      if (_subtitleTracks.isNotEmpty)
        PopupMenuButton<int>(
          tooltip: 'Subtitles',
          icon: Icon(_activeSubtitle == null ? Icons.subtitles_off_outlined : Icons.subtitles, color: Colors.white),
          onSelected: (i) => _selectSubtitle(i < 0 ? null : _subtitleTracks[i]),
          itemBuilder: (_) => [
            CheckedPopupMenuItem(value: -1, checked: _activeSubtitle == null, child: const Text('Off')),
            for (var i = 0; i < _subtitleTracks.length; i++)
              CheckedPopupMenuItem(
                value: i,
                checked: _activeSubtitle?.url == _subtitleTracks[i].url,
                child: Text(_subtitleTracks[i].label),
              ),
          ],
        ),
      if (_servers.length > 1)
        PopupMenuButton<int>(
          tooltip: 'Server',
          icon: const Icon(Icons.dns_outlined, color: Colors.white),
          onSelected: (i) {
            _failedServers.clear();
            _startServer(i);
          },
          itemBuilder: (_) => [
            for (var i = 0; i < _servers.length; i++)
              CheckedPopupMenuItem(value: i, checked: i == _serverIndex, child: Text(_servers[i].name)),
          ],
        ),
    ];
  }

  Widget _buildOverlay() {
    return SafeArea(
      child: Stack(
        children: [
          Positioned(
            top: 4,
            left: 4,
            right: 4,
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(Icons.arrow_back, color: Colors.white),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
                Expanded(
                  child: Text(_label,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white)),
                ),
                if (_isShow) ..._actions().take(2),
              ],
            ),
          ),
          Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_phase != _Phase.failed) const Spinner(radius: 16),
                  if (_phase == _Phase.failed) const Icon(Icons.error_outline, color: Colors.white54, size: 48),
                  const SizedBox(height: 16),
                  Text(_status, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
                  if (_servers.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        for (var i = 0; i < _servers.length; i++)
                          ChoiceChip(
                            label: Text(_servers[i].name),
                            selected: i == _serverIndex && _phase == _Phase.detecting,
                            onSelected: (_) {
                              _failedServers.clear();
                              _startServer(i);
                            },
                          ),
                      ],
                    ),
                  ],
                  if (_phase == _Phase.failed && _servers.isEmpty) ...[
                    const SizedBox(height: 16),
                    FilledButton(onPressed: _loadContent, child: const Text('Retry')),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetector() {
    final embed = _servers[_serverIndex].embedUrl;
    return InAppWebView(
      // New identity per attempt: a fresh WebView + session every time, so a
      // previous episode's cookies/cache can never resolve to its old stream.
      key: ValueKey(_detectorKey),
      initialUrlRequest: URLRequest(
        url: WebUri(embed),
        headers: {'Referer': SiteDomain.live(_contentLink)},
        cachePolicy: URLRequestCachePolicy.RELOAD_IGNORING_LOCAL_AND_REMOTE_CACHE_DATA,
      ),
      initialSettings: InAppWebViewSettings(
        userAgent: Config.userAgent,
        javaScriptEnabled: true,
        mediaPlaybackRequiresUserGesture: false,
        allowsInlineMediaPlayback: true,
        incognito: true,
        cacheEnabled: false,
        useShouldInterceptRequest: true,
        useOnLoadResource: true,
        supportMultipleWindows: false,
        javaScriptCanOpenWindowsAutomatically: false,
      ),
      initialUserScripts: UnmodifiableListView([
        UserScript(
          source: _interceptJs,
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
          forMainFrameOnly: false,
        ),
      ]),
      onWebViewCreated: (c) {
        c.addJavaScriptHandler(
          handlerName: 'streamDetector',
          callback: (args) {
            if (args.isNotEmpty) _onJsMessage(args.first);
            return null;
          },
        );
      },
      onLoadStart: (c, url) {
        _pageUrl = url?.toString() ?? _pageUrl;
        _onCandidateUrl(url?.toString());
      },
      onLoadStop: (c, url) {
        _pageUrl = url?.toString() ?? _pageUrl;
        Future.delayed(const Duration(seconds: 2), () {
          if (mounted && _phase == _Phase.detecting) c.evaluateJavascript(source: _autoPlayJs);
        });
      },
      onLoadResource: (c, resource) => _onCandidateUrl(resource.url?.toString()),
      shouldInterceptRequest: (c, request) async {
        _onCandidateUrl(request.url.toString());
        return null;
      },
      // Swallow pop-ups/ads the embed tries to open.
      onCreateWindow: (c, action) async => false,
    );
  }
}

/// Reports every `.m3u8` / subtitle URL the embed requests (XHR, fetch, media
/// elements, JW Player / Video.js configs). Ported from the iOS app; posts to
/// the Flutter handler directly or, from iframes without the bridge, via the
/// top window.
const _interceptJs = r'''
(function() {
  if (window.__onehdHooked) return;
  window.__onehdHooked = true;
  var queue = [];
  function flush() {
    var bridge = window.flutter_inappwebview && window.flutter_inappwebview.callHandler;
    if (bridge) {
      while (queue.length) { try { window.flutter_inappwebview.callHandler('streamDetector', queue.shift()); } catch (e) {} }
    } else if (window.top !== window) {
      while (queue.length) { try { window.top.postMessage({__onehd: queue.shift()}, '*'); } catch (e) { queue.shift(); } }
    }
  }
  function post(msg) { queue.push(JSON.stringify(msg)); flush(); }
  setInterval(flush, 500);
  window.addEventListener('flutterInAppWebViewPlatformReady', flush);
  window.addEventListener('message', function(ev) {
    if (ev.data && ev.data.__onehd) { queue.push(ev.data.__onehd); flush(); }
  });

  var seenStreams = {}, seenSubs = {};
  function reportStream(url) {
    if (url && typeof url === 'string' && url.indexOf('.m3u8') !== -1 && !seenStreams[url]) {
      seenStreams[url] = true;
      try { url = new URL(url, location.href).href; } catch (e) {}
      post({type: 'stream', url: url});
    }
  }
  function reportSub(url, label, lang) {
    if (url && typeof url === 'string' && !seenSubs[url]) {
      seenSubs[url] = true;
      try { url = new URL(url, location.href).href; } catch (e) {}
      post({type: 'subtitle', url: url, label: label || '', lang: lang || ''});
    }
  }
  function isSub(u) { return u && (u.indexOf('.vtt') !== -1 || u.indexOf('.srt') !== -1); }
  function scanObject(obj, depth) {
    if (!obj || typeof obj !== 'object' || (depth || 0) > 6) return;
    if (Array.isArray(obj)) { obj.forEach(function(i) { scanObject(i, (depth || 0) + 1); }); return; }
    var u = obj.file || obj.url || obj.src || '';
    var kind = (obj.kind || '').toLowerCase();
    if (typeof u === 'string' && u && (kind === 'captions' || kind === 'subtitles' || isSub(u))) {
      reportSub(u, obj.label || obj.language || obj.lang || '', obj.language || obj.lang || '');
    }
    ['tracks', 'subtitles', 'captions', 'subs', 'textTracks', 'sources'].forEach(function(k) {
      if (obj[k]) scanObject(obj[k], (depth || 0) + 1);
    });
  }
  function scanText(text) {
    if (!text) return;
    try { scanObject(JSON.parse(text)); } catch (e) {}
    var m = text.match(/https?:[^"'\s]+\.vtt/g);
    if (m) m.forEach(function(u) { reportSub(u.replace(/\\\//g, '/'), '', ''); });
    var s = text.match(/https?:[^"'\s]+\.m3u8[^"'\s]*/g);
    if (s) s.forEach(function(u) { reportStream(u.replace(/\\\//g, '/')); });
  }

  var origOpen = XMLHttpRequest.prototype.open, origSend = XMLHttpRequest.prototype.send;
  XMLHttpRequest.prototype.open = function(method, url) {
    this.__u = String(url);
    reportStream(this.__u);
    if (isSub(this.__u)) reportSub(this.__u, '', '');
    return origOpen.apply(this, arguments);
  };
  XMLHttpRequest.prototype.send = function() {
    var xhr = this;
    xhr.addEventListener('load', function() {
      try { if (typeof xhr.responseText === 'string' && xhr.responseText.length < 2000000) scanText(xhr.responseText); } catch (e) {}
    });
    return origSend.apply(this, arguments);
  };

  if (window.fetch) {
    var origFetch = window.fetch;
    window.fetch = function(input) {
      var url = (typeof input === 'string') ? input : (input && input.url ? input.url : '');
      reportStream(url);
      if (isSub(url)) reportSub(url, '', '');
      return origFetch.apply(this, arguments).then(function(res) {
        try {
          var ct = (res.headers && res.headers.get('content-type')) || '';
          if (ct.indexOf('json') !== -1 || ct.indexOf('text') !== -1 || ct.indexOf('mpegurl') !== -1) {
            res.clone().text().then(scanText).catch(function() {});
          }
        } catch (e) {}
        return res;
      });
    };
  }

  function fullScan() {
    document.querySelectorAll('video, source').forEach(function(v) {
      if (v.src) reportStream(v.src);
      if (v.currentSrc) reportStream(v.currentSrc);
    });
    document.querySelectorAll('track').forEach(function(t) {
      if (t.src) reportSub(t.src, t.label || '', t.srclang || '');
    });
    if (typeof jwplayer !== 'undefined') {
      try {
        var pl = jwplayer().getPlaylist();
        if (pl) pl.forEach(function(item) {
          if (item.file) reportStream(item.file);
          (item.sources || []).forEach(function(s) { reportStream(s.file); });
          if (item.tracks) scanObject({tracks: item.tracks});
        });
      } catch (e) {}
    }
    document.querySelectorAll('script:not([src])').forEach(function(s) { scanText(s.textContent); });
  }
  document.addEventListener('DOMContentLoaded', fullScan);
  setInterval(fullScan, 2000);
})();
''';

/// Nudges the embed's player to start so it requests its stream.
const _autoPlayJs = r'''
(function() {
  function tryPlay() {
    try { if (typeof jwplayer !== 'undefined') { jwplayer().play(); return; } } catch (e) {}
    var vjs = document.querySelector('.video-js');
    if (vjs && vjs.player) { try { vjs.player.play(); return; } catch (e) {} }
    var v = document.querySelector('video');
    if (v) { v.muted = true; var p = v.play(); if (p && p.catch) p.catch(function() {}); return; }
    var sels = ['.jw-icon-playback', '.jw-display-icon-container', '.vjs-big-play-button', '[class*="play-btn"]',
                '[class*="playBtn"]', 'button[aria-label*="Play"]', '.play-button', '#play-btn', '.plyr__control--overlaid'];
    for (var i = 0; i < sels.length; i++) { var b = document.querySelector(sels[i]); if (b) { b.click(); return; } }
  }
  tryPlay(); setTimeout(tryPlay, 2000); setTimeout(tryPlay, 4000);
})();
''';
