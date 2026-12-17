import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' show AudioTrack;
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/site_domain.dart';
import '../../domain/dub.dart';
import '../common/ios_style.dart';
import '../common/subtitle_text.dart';
import 'player_view_model.dart';
import 'stream_detector_js.dart';

/// Full-screen player. Renders [PlayerViewModel]'s state: a loading / server
/// picker overlay, the hidden stream-detector WebView, or the video.
class PlayerScreen extends ConsumerStatefulWidget {
  final PlayerArgs args;
  const PlayerScreen({super.key, required this.args});

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen> {
  static bool get _isMobile =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.android);

  @override
  void initState() {
    super.initState();
    if (_isMobile) SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    if (_isMobile) SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = playerViewModelProvider(widget.args);
    final s = ref.watch(provider);
    final vm = ref.read(provider.notifier);
    final video = vm.video;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          if (s.phase == PlayerPhase.detecting)
            Positioned(
              left: 0,
              top: 0,
              width: 2,
              height: 2,
              child: _StreamDetector(key: ValueKey(s.detectorKey), embedUrl: s.server!.embedUrl, referer: vm.contentLink, vm: vm),
            ),
          if (s.phase == PlayerPhase.playing && video != null)
            Positioned.fill(child: _VideoView(video: video, state: s, vm: vm))
          else
            Positioned.fill(child: _LoadingOverlay(state: s, vm: vm)),
        ],
      ),
    );
  }
}

/// Toolbar buttons shared by the video controls and the loading overlay.
List<Widget> _episodeButtons(PlayerViewModel vm) => [
      if (vm.isShow) ...[
        IconButton(
          tooltip: 'Previous episode',
          icon: const Icon(Icons.skip_previous, color: Colors.white),
          onPressed: vm.hasPrevious ? vm.previousEpisode : null,
        ),
        IconButton(
          tooltip: 'Next episode',
          icon: const Icon(Icons.skip_next, color: Colors.white),
          onPressed: vm.hasNext ? vm.nextEpisode : null,
        ),
      ],
    ];

class _VideoView extends StatelessWidget {
  final VideoController video;
  final PlayerState state;
  final PlayerViewModel vm;
  const _VideoView({required this.video, required this.state, required this.vm});

  @override
  Widget build(BuildContext context) {
    final s = state;
    final topBar = <Widget>[
      IconButton(
        icon: const Icon(Icons.arrow_back, color: Colors.white),
        onPressed: () => Navigator.of(context).maybePop(),
      ),
      Expanded(
        child: Text(vm.label,
            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 16)),
      ),
      ..._episodeButtons(vm),
      if (s.subtitles.isNotEmpty)
        PopupMenuButton<int>(
          tooltip: 'Subtitles',
          icon: Icon(s.activeSubtitle == null ? Icons.subtitles_off_outlined : Icons.subtitles, color: Colors.white),
          onSelected: (i) => vm.selectSubtitle(i < 0 ? null : s.subtitles[i]),
          itemBuilder: (_) => [
            CheckedPopupMenuItem(value: -1, checked: s.activeSubtitle == null, child: const Text('Off')),
            for (var i = 0; i < s.subtitles.length; i++)
              CheckedPopupMenuItem(value: i, checked: s.activeSubtitle == s.subtitles[i], child: Text(s.subtitles[i].label)),
          ],
        ),
      if (s.hasAudioChoice) _AudioMenu(state: s, vm: vm),
      if (s.servers.length > 1 && s.selectedDub == null)
        PopupMenuButton<int>(
          tooltip: 'Server',
          icon: const Icon(Icons.dns_outlined, color: Colors.white),
          onSelected: vm.selectServer,
          itemBuilder: (_) => [
            for (var i = 0; i < s.servers.length; i++)
              CheckedPopupMenuItem(value: i, checked: i == s.serverIndex, child: Text(s.servers[i].name)),
          ],
        ),
    ];
    final mobile = MaterialVideoControlsThemeData(topButtonBar: topBar, seekGesture: true);
    final desktop = MaterialDesktopVideoControlsThemeData(topButtonBar: topBar);
    return MaterialVideoControlsTheme(
      normal: mobile,
      fullscreen: mobile,
      child: MaterialDesktopVideoControlsTheme(
        normal: desktop,
        fullscreen: desktop,
        child: Video(
          controller: video,
          controls: AdaptiveVideoControls,
          // Sizes are screen points, like iOS (media_kit would scale by video area).
          subtitleViewConfiguration: SubtitleViewConfiguration(
            style: subtitleTextStyle(vm.subtitleStyle),
            textScaler: TextScaler.noScaling,
            padding: EdgeInsets.fromLTRB(16, 0, 16, vm.subtitleStyle.bottomOffset),
          ),
        ),
      ),
    );
  }
}

class _LoadingOverlay extends StatelessWidget {
  final PlayerState state;
  final PlayerViewModel vm;
  const _LoadingOverlay({required this.state, required this.vm});

  @override
  Widget build(BuildContext context) {
    final s = state;
    final failed = s.phase == PlayerPhase.failed;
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
                  child: Text(vm.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white)),
                ),
                ..._episodeButtons(vm),
              ],
            ),
          ),
          Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (failed)
                    const Icon(Icons.error_outline, color: Colors.white54, size: 48)
                  else
                    const Spinner(radius: 16),
                  const SizedBox(height: 16),
                  Text(s.status, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
                  if (s.servers.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        for (var i = 0; i < s.servers.length; i++)
                          SeasonChip(
                            text: s.servers[i].name,
                            selected: i == s.serverIndex && s.phase == PlayerPhase.detecting,
                            onTap: () => vm.selectServer(i),
                          ),
                      ],
                    ),
                  ],
                  if (failed && s.servers.isEmpty) ...[
                    const SizedBox(height: 16),
                    TextButton(onPressed: vm.retry, child: const Text('Retry', style: TextStyle(color: Ios.blue))),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Tiny hidden WebView that loads the embed page and reports every URL it
/// touches to the view model. A new key per attempt → fresh WebView + session,
/// so a previous episode's cookies/cache can't resolve to its old stream.
class _StreamDetector extends StatelessWidget {
  final String embedUrl;
  final String referer;
  final PlayerViewModel vm;
  const _StreamDetector({super.key, required this.embedUrl, required this.referer, required this.vm});

  @override
  Widget build(BuildContext context) {
    return InAppWebView(
      initialUrlRequest: URLRequest(
        url: WebUri(embedUrl),
        headers: {'Referer': SiteDomain.live(referer)},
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
        UserScript(source: interceptJs, injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START, forMainFrameOnly: false),
      ]),
      onWebViewCreated: (c) => c.addJavaScriptHandler(
        handlerName: 'streamDetector',
        callback: (args) {
          if (args.isNotEmpty) vm.onJsMessage(args.first);
          return null;
        },
      ),
      onLoadStart: (c, url) {
        vm.onPageUrl(url?.toString());
        vm.onCandidateUrl(url?.toString());
      },
      onLoadStop: (c, url) {
        vm.onPageUrl(url?.toString());
        // Nudge the embed's player so it requests its stream.
        Future.delayed(const Duration(seconds: 2), () {
          if (vm.isDetecting) c.evaluateJavascript(source: autoPlayJs);
        });
      },
      onLoadResource: (c, resource) => vm.onCandidateUrl(resource.url?.toString()),
      shouldInterceptRequest: (c, request) async {
        vm.onCandidateUrl(request.url.toString());
        return null;
      },
      // Swallow pop-ups/ads the embed tries to open.
      onCreateWindow: (c, action) async => false,
    );
  }
}

/// Audio picker (iOS "Audio" button): the original audio — or the stream's own
/// renditions when it has several — then the Ukrainian dubs.
class _AudioMenu extends StatelessWidget {
  final PlayerState state;
  final PlayerViewModel vm;
  const _AudioMenu({required this.state, required this.vm});

  static const _original = 'original';

  static String _trackLabel(AudioTrack t, int i) =>
      [t.title, t.language].whereType<String>().where((x) => x.isNotEmpty).join(' · ').ifEmpty('Track ${i + 1}');

  @override
  Widget build(BuildContext context) {
    final s = state;
    final onOriginal = s.selectedDub == null;
    final ownTracks = onOriginal && s.streamAudioTracks.length > 1;
    return PopupMenuButton<Object>(
      tooltip: 'Audio',
      icon: const Icon(Icons.record_voice_over_outlined, color: Colors.white),
      onSelected: (v) => switch (v) {
        AudioTrack t => vm.selectStreamAudio(t),
        DubSource d => vm.selectAudio(d),
        _ => vm.selectAudio(null),
      },
      itemBuilder: (_) => [
        if (ownTracks)
          for (var i = 0; i < s.streamAudioTracks.length; i++)
            CheckedPopupMenuItem<Object>(
              value: s.streamAudioTracks[i],
              checked: s.streamAudioTracks[i].id == s.activeStreamAudioId,
              child: Text(_trackLabel(s.streamAudioTracks[i], i)),
            )
        else
          CheckedPopupMenuItem<Object>(value: _original, checked: onOriginal, child: const Text('Original')),
        for (final d in s.dubs)
          CheckedPopupMenuItem<Object>(value: d, checked: d == s.selectedDub, child: Text(d.name)),
      ],
    );
  }
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
