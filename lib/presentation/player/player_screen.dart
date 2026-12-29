import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:window_manager/window_manager.dart' show DragToMoveArea;

import '../../core/site_domain.dart';
import '../../data/platform/pip_service.dart';
import '../../data/providers.dart';
import '../common/ios_style.dart';
import '../common/subtitle_text.dart';
import 'player_controls.dart';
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
    // In the PiP window: just the picture — no controls, overlays or detector UI.
    final inPip = ref.watch(inPipProvider).value ?? false;
    if (inPip && video != null) {
      return Scaffold(
        backgroundColor: Colors.black,
        // Android: this screen *is* the PiP window. iOS / macOS: a native player
        // is in the PiP window; show AVKit's usual placeholder here.
        body: PipService.isMiniWindow
            ? _MiniPlayer(video: video, state: s, vm: vm)
            : PipService.isHandOff
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.picture_in_picture_alt_rounded, size: 56, color: Colors.white38),
                    const SizedBox(height: 12),
                    Text('Playing in Picture in Picture', style: Ios.body.copyWith(color: Colors.white54)),
                  ],
                ),
              )
            : _VideoView(video: video, state: s, vm: vm, controls: false),
      );
    }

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
              child: _StreamDetector(
                key: ValueKey(s.detectorKey),
                embedUrl: s.server!.embedUrl,
                referer: vm.contentLink,
                vm: vm,
              ),
            ),
          if (s.phase == PlayerPhase.playing && video != null)
            Positioned.fill(
              child: _VideoView(video: video, state: s, vm: vm),
            )
          else
            Positioned.fill(
              child: _LoadingOverlay(state: s, vm: vm),
            ),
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
  final bool controls;
  const _VideoView({required this.video, required this.state, required this.vm, this.controls = true});

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: Video(
            controller: video,
            controls: NoVideoControls,
            // PlayerViewModel keeps the screen on (KeepAwakeService); media_kit's
            // own wakelock would switch it off whenever this view is rebuilt.
            wakelock: false,
            // Sizes are screen points, like iOS (media_kit would scale by video area).
            subtitleViewConfiguration: SubtitleViewConfiguration(
              style: subtitleTextStyle(vm.subtitleStyle),
              textScaler: TextScaler.noScaling,
              padding: EdgeInsets.fromLTRB(16, 0, 16, vm.subtitleStyle.bottomOffset),
            ),
          ),
        ),
        if (controls)
          Positioned.fill(
            child: IosPlayerControls(state: state, vm: vm, onClose: () => Navigator.of(context).maybePop()),
          ),
      ],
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
                  child: Text(
                    vm.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white),
                  ),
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
                  Text(
                    s.status,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70),
                  ),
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
                    TextButton(
                      onPressed: vm.retry,
                      child: const Text('Retry', style: TextStyle(color: Ios.blue)),
                    ),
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
        UserScript(
          source: interceptJs,
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
          forMainFrameOnly: false,
        ),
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

/// Windows mini player (the app window as an always-on-top PiP): drag the
/// video to move it; hover for play / pause and restore; double-click restores.
class _MiniPlayer extends StatefulWidget {
  final VideoController video;
  final PlayerState state;
  final PlayerViewModel vm;
  const _MiniPlayer({required this.video, required this.state, required this.vm});

  @override
  State<_MiniPlayer> createState() => _MiniPlayerState();
}

class _MiniPlayerState extends State<_MiniPlayer> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final vm = widget.vm;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Stack(
        children: [
          Positioned.fill(
            child: _VideoView(video: widget.video, state: widget.state, vm: vm, controls: false),
          ),
          Positioned.fill(
            child: GestureDetector(
              onDoubleTap: vm.exitPip,
              child: DragToMoveArea(child: const SizedBox.expand()),
            ),
          ),
          if (_hover)
            Positioned(
              right: 6,
              top: 6,
              child: Row(
                children: [
                  _MiniButton(
                    icon: Icons.play_arrow_rounded,
                    altIcon: Icons.pause_rounded,
                    playing: vm.player?.state.playing ?? false,
                    onTap: () {
                      vm.togglePlay();
                      setState(() {});
                    },
                  ),
                  const SizedBox(width: 6),
                  _MiniButton(icon: Icons.open_in_full_rounded, onTap: vm.exitPip, tooltip: 'Back to the app'),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _MiniButton extends StatelessWidget {
  final IconData icon;
  final IconData? altIcon;
  final bool playing;
  final VoidCallback onTap;
  final String? tooltip;
  const _MiniButton({required this.icon, required this.onTap, this.altIcon, this.playing = false, this.tooltip});

  @override
  Widget build(BuildContext context) {
    final button = Material(
      color: Colors.black.withValues(alpha: 0.6),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Icon(playing && altIcon != null ? altIcon : icon, color: Colors.white, size: 18),
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}
