import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/site_domain.dart';
import '../../data/providers.dart';
import '../../data/repositories/progress_repository.dart';
import '../../data/repositories/watched_repository.dart';
import '../../domain/models.dart';
import '../../domain/subtitle_style.dart';
import '../common/library_notifiers.dart';

/// What to play: a movie (no episodes) or one episode of a list.
class PlayerArgs {
  final String title;
  final String watchUrl;
  final List<Episode> episodes;
  final int episodeIndex;

  /// Poster for the synced resume point (movies only, like iOS).
  final String thumbnail;

  const PlayerArgs({
    required this.title,
    required this.watchUrl,
    this.episodes = const [],
    this.episodeIndex = 0,
    this.thumbnail = '',
  });

  @override
  bool operator ==(Object other) =>
      other is PlayerArgs &&
      other.title == title &&
      other.watchUrl == watchUrl &&
      other.episodeIndex == episodeIndex &&
      listEquals(other.episodes.map((e) => e.link).toList(), episodes.map((e) => e.link).toList());

  @override
  int get hashCode => Object.hash(title, watchUrl, episodeIndex, episodes.length);
}

enum PlayerPhase { loadingServers, detecting, playing, failed }

class PlayerState {
  final PlayerPhase phase;
  final String status;
  final List<ServerOption> servers;
  final int serverIndex;
  final int episodeIndex;

  /// Bumped for every detection attempt — keys a brand-new WebView/session.
  final int detectorKey;
  final List<SubtitleInfo> subtitles;
  final SubtitleInfo? activeSubtitle;

  const PlayerState({
    this.phase = PlayerPhase.loadingServers,
    this.status = 'Loading…',
    this.servers = const [],
    this.serverIndex = 0,
    this.episodeIndex = 0,
    this.detectorKey = 0,
    this.subtitles = const [],
    this.activeSubtitle,
  });

  ServerOption? get server => servers.isEmpty ? null : servers[serverIndex];

  PlayerState copyWith({
    PlayerPhase? phase,
    String? status,
    List<ServerOption>? servers,
    int? serverIndex,
    int? episodeIndex,
    int? detectorKey,
    List<SubtitleInfo>? subtitles,
    SubtitleInfo? Function()? activeSubtitle,
  }) =>
      PlayerState(
        phase: phase ?? this.phase,
        status: status ?? this.status,
        servers: servers ?? this.servers,
        serverIndex: serverIndex ?? this.serverIndex,
        episodeIndex: episodeIndex ?? this.episodeIndex,
        detectorKey: detectorKey ?? this.detectorKey,
        subtitles: subtitles ?? this.subtitles,
        activeSubtitle: activeSubtitle != null ? activeSubtitle() : this.activeSubtitle,
      );
}

/// Drives playback (`WatchMovieViewModel` + the detector coordinator on iOS):
///
/// 1. fetch the watch page's server list;
/// 2. the screen loads the server's embed page in a hidden WebView and reports
///    every URL it sees here ([onCandidateUrl] / [onJsMessage]);
/// 3. once an `.m3u8` settles, play it natively with media_kit, using the embed
///    page as Referer/Origin; fall back to the next server on timeout/error.
///
/// Also owns resume position, the 5-minute watched mark and auto-next.
class PlayerViewModel extends Notifier<PlayerState> {
  PlayerViewModel(this.args);
  final PlayerArgs args;

  static const detectionTimeout = Duration(seconds: 25);
  static const settleDelay = Duration(seconds: 3);

  // Detection (reset for every attempt).
  final List<String> _streams = [];
  final Map<String, SubtitleInfo> _detectedSubs = {};
  final Set<int> _failedServers = {};
  String? _pageUrl;
  Timer? _settle;
  Timer? _timeout;

  // Captured in build(): `ref` can't be used from onDispose, which saves progress.
  late ProgressRepository _progress;

  /// Read once when the player opens (like iOS); edits apply to the next one.
  late SubtitleStyle subtitleStyle;

  // Playback resources.
  Player? _player;
  VideoController? _video;
  final List<StreamSubscription> _subs = [];
  Timer? _progressTimer;
  String _lastLink = '';

  /// The video surface's controller while [PlayerPhase.playing].
  VideoController? get video => _video;

  bool get isShow => args.episodes.isNotEmpty;
  String get contentLink => isShow ? args.episodes[state.episodeIndex].link : args.watchUrl;
  String get label => isShow ? '${args.title} — ${args.episodes[state.episodeIndex].label}' : args.title;
  bool get hasPrevious => isShow && state.episodeIndex > 0;
  bool get hasNext => isShow && state.episodeIndex < args.episodes.length - 1;
  bool get isDetecting => state.phase == PlayerPhase.detecting;

  void previousEpisode() => goToEpisode(state.episodeIndex - 1);
  void nextEpisode() => goToEpisode(state.episodeIndex + 1);

  @override
  PlayerState build() {
    _progress = ref.read(progressRepositoryProvider);
    subtitleStyle = ref.read(settingsRepositoryProvider).subtitleStyle();
    ref.onDispose(() {
      _cancelDetection();
      _releasePlayer();
    });
    Future.microtask(_loadServers);
    return PlayerState(episodeIndex: args.episodeIndex);
  }

  // ----------------------------------------------------------------- servers

  Future<void> _loadServers() async {
    final link = contentLink;
    _cancelDetection();
    await _releasePlayer();
    _failedServers.clear();
    state = state.copyWith(phase: PlayerPhase.loadingServers, status: 'Loading servers…', servers: const []);
    try {
      final servers = await ref.read(streamRepositoryProvider).servers(link);
      if (!ref.mounted || link != contentLink) return;
      if (servers.isEmpty) {
        state = state.copyWith(phase: PlayerPhase.failed, status: 'No streaming servers found for this title.');
        return;
      }
      state = state.copyWith(servers: servers);
      _startServer(0);
    } catch (_) {
      if (ref.mounted && link == contentLink) {
        state = state.copyWith(phase: PlayerPhase.failed, status: 'Could not load the watch page.');
      }
    }
  }

  void retry() => _loadServers();

  /// User picked a server: start over from it.
  void selectServer(int index) {
    _failedServers.clear();
    _startServer(index);
  }

  void _startServer(int index) {
    _cancelDetection();
    _releasePlayer();
    _streams.clear();
    _detectedSubs.clear();
    _pageUrl = null;
    state = state.copyWith(
      serverIndex: index,
      detectorKey: state.detectorKey + 1,
      phase: PlayerPhase.detecting,
      status: 'Finding stream on ${state.servers[index].name}…',
      subtitles: const [],
      activeSubtitle: () => null,
    );
    _timeout = Timer(detectionTimeout, () => _serverFailed('timed out'));
  }

  /// Moves on to the next untried server, or shows the server picker.
  void _serverFailed(String reason) {
    if (!ref.mounted) return;
    debugPrint('[detector] ${state.server?.name ?? '-'} failed: $reason');
    _failedServers.add(state.serverIndex);
    for (var i = 0; i < state.servers.length; i++) {
      if (!_failedServers.contains(i)) return _startServer(i);
    }
    _cancelDetection();
    _releasePlayer();
    state = state.copyWith(phase: PlayerPhase.failed, status: 'No playable stream found ($reason). Try another server.');
  }

  void _cancelDetection() {
    _settle?.cancel();
    _settle = null;
    _timeout?.cancel();
  }

  // --------------------------------------------------------------- detection

  /// The detector's current main-frame URL (used as Referer for the stream).
  void onPageUrl(String? url) {
    if (url != null && url.startsWith('http')) _pageUrl = url;
  }

  /// Any URL the embed page loads (resource, request, navigation).
  void onCandidateUrl(String? url) {
    if (url == null || state.phase != PlayerPhase.detecting) return;
    final lower = url.toLowerCase();
    if (lower.contains('.m3u8')) {
      if (!_streams.contains(url)) _streams.add(url);
      // Give the page a moment to also expose its subtitle tracks.
      _settle ??= Timer(settleDelay, _onStreamSettled);
    } else if (lower.contains('.vtt') || lower.contains('.srt')) {
      _detectedSubs.putIfAbsent(url, () => SubtitleInfo(url, '', ''));
    }
  }

  /// Messages posted by the injected script: `{type: stream|subtitle, url, …}`.
  void onJsMessage(Object? raw) {
    try {
      final msg = (raw is String ? jsonDecode(raw) : raw) as Map;
      final url = msg['url'] as String?;
      if (url == null || url.isEmpty) return;
      if (msg['type'] == 'stream') {
        onCandidateUrl(url);
      } else if (msg['type'] == 'subtitle') {
        final label = (msg['label'] ?? '') as String;
        final lang = (msg['lang'] ?? '') as String;
        if (_detectedSubs[url]?.label.isNotEmpty ?? false) return;
        _detectedSubs[url] = SubtitleInfo(url, label.isNotEmpty ? label : lang, lang);
      }
    } catch (_) {}
  }

  void _onStreamSettled() {
    _settle = null;
    if (!ref.mounted || state.phase != PlayerPhase.detecting || _streams.isEmpty) return;
    _cancelDetection();
    final referer = _pageUrl ?? state.server!.embedUrl;
    debugPrint('[detector] playing ${_streams.first} referer=$referer subs=${_detectedSubs.length}');
    _startPlayback(_streams.first, referer, _detectedSubs.values.toList());
  }

  // ---------------------------------------------------------------- playback

  Future<void> _startPlayback(String streamUrl, String referer, List<SubtitleInfo> subs) async {
    final refUri = Uri.parse(referer);
    final player = Player();
    _player = player;
    _video = VideoController(player);
    final link = contentLink;
    _lastLink = link;

    state = state.copyWith(
      phase: PlayerPhase.playing,
      subtitles: [
        for (var i = 0; i < subs.length; i++)
          SubtitleInfo(subs[i].url, subs[i].label.isNotEmpty ? subs[i].label : 'Track ${i + 1}', subs[i].language),
      ],
      activeSubtitle: () => null,
    );

    final resumeAt = _progress.position(link);
    var resumed = false;
    _subs.addAll([
      player.stream.duration.listen((d) {
        if (resumed || d <= Duration.zero) return;
        resumed = true;
        if (resumeAt != null && resumeAt < d - const Duration(seconds: 30)) player.seek(resumeAt);
      }),
      // An error before anything played means the stream is unusable.
      player.stream.error.listen((e) {
        debugPrint('[player] error: $e');
        if (_player == player && player.state.position == Duration.zero) _serverFailed('player error');
      }),
      player.stream.position.listen((pos) {
        if (pos >= WatchedRepository.threshold) ref.read(watchedProvider.notifier).markWatched(link);
      }),
      player.stream.completed.listen((done) {
        if (done && hasNext) goToEpisode(state.episodeIndex + 1);
      }),
    ]);
    _progressTimer = Timer.periodic(const Duration(seconds: 10), (_) => _saveProgress());

    await player.open(Media(streamUrl, httpHeaders: {
      'Referer': referer,
      'Origin': '${refUri.scheme}://${refUri.host}',
      'User-Agent': Config.userAgent,
    }));

    // "Show subtitles automatically": English if there is one, else the first track.
    final tracks = state.subtitles;
    if (subtitleStyle.enabledByDefault && tracks.isNotEmpty && _player == player) {
      final english = tracks.where((t) => t.label.toLowerCase().contains('english') || t.language.toLowerCase().startsWith('en'));
      await selectSubtitle(english.firstOrNull ?? tracks.first);
    }
  }

  void goToEpisode(int index) {
    if (!isShow || index < 0 || index >= args.episodes.length) return;
    _saveProgress();
    state = state.copyWith(episodeIndex: index);
    _loadServers();
  }

  Future<void> selectSubtitle(SubtitleInfo? s) async {
    state = state.copyWith(activeSubtitle: () => s);
    await _player?.setSubtitleTrack(
      s == null ? SubtitleTrack.no() : SubtitleTrack.uri(s.url, title: s.label, language: s.language),
    );
  }

  /// Movies carry display metadata so other devices can show them in Continue
  /// Watching; episodes get theirs from the favorited show (same as iOS).
  void _saveProgress({bool force = false}) {
    final p = _player;
    if (p == null || p.state.duration <= Duration.zero) return;
    _progress.save(
      _lastLink,
      p.state.position,
      p.state.duration,
      title: isShow ? '' : args.title,
      thumbnail: isShow ? '' : args.thumbnail,
      contentType: isShow ? '' : 'Movie',
      force: force,
    );
  }

  Future<void> _releasePlayer() async {
    _saveProgress(force: true);
    _progressTimer?.cancel();
    _progressTimer = null;
    final subs = List.of(_subs);
    _subs.clear();
    for (final s in subs) {
      await s.cancel();
    }
    final p = _player;
    _player = null;
    _video = null;
    await p?.dispose();
  }
}

/// One player per screen; disposing the provider releases mpv and timers.
final playerViewModelProvider =
    NotifierProvider.autoDispose.family<PlayerViewModel, PlayerState, PlayerArgs>(PlayerViewModel.new);
