// Scripts injected into the embed page by the stream detector WebView.

/// Reports every `.m3u8` / subtitle URL the embed requests (XHR, fetch, media
/// elements, JW Player / Video.js configs). Ported from the iOS app; posts to
/// the Flutter handler directly or, from iframes without the bridge, via the
/// top window.
const interceptJs = r'''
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
const autoPlayJs = r'''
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
