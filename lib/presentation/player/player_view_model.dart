import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/site_domain.dart';
import '../../data/platform/keep_awake_service.dart';
import '../../data/platform/media_keys_service.dart';
import '../../data/platform/pip_service.dart';
import '../../data/providers.dart';
import '../../data/repositories/progress_repository.dart';
import '../../data/repositories/watched_repository.dart';
import '../../domain/dub.dart';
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

  /// Ukrainian dubs found for this item (empty until the lookup finishes).
  final List<DubSource> dubs;

  /// The dub being played; null = original audio from the 1hd servers.
  final DubSource? selectedDub;

  /// The stream's own audio renditions, when it has more than one.
  final List<AudioTrack> streamAudioTracks;
  final String? activeStreamAudioId;

  bool get hasAudioChoice => dubs.isNotEmpty || selectedDub != null || streamAudioTracks.length > 1;

  const PlayerState({
    this.phase = PlayerPhase.loadingServers,
    this.status = 'Loading…',
    this.servers = const [],
    this.serverIndex = 0,
    this.episodeIndex = 0,
    this.detectorKey = 0,
    this.subtitles = const [],
    this.activeSubtitle,
    this.dubs = const [],
    this.selectedDub,
    this.streamAudioTracks = const [],
    this.activeStreamAudioId,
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
    List<DubSource>? dubs,
    DubSource? Function()? selectedDub,
    List<AudioTrack>? streamAudioTracks,
    String? Function()? activeStreamAudioId,
  }) => PlayerState(
    phase: phase ?? this.phase,
    status: status ?? this.status,
    servers: servers ?? this.servers,
    serverIndex: serverIndex ?? this.serverIndex,
    episodeIndex: episodeIndex ?? this.episodeIndex,
    detectorKey: detectorKey ?? this.detectorKey,
    subtitles: subtitles ?? this.subtitles,
    activeSubtitle: activeSubtitle != null ? activeSubtitle() : this.activeSubtitle,
    dubs: dubs ?? this.dubs,
    selectedDub: selectedDub != null ? selectedDub() : this.selectedDub,
    streamAudioTracks: streamAudioTracks ?? this.streamAudioTracks,
    activeStreamAudioId: activeStreamAudioId != null ? activeStreamAudioId() : this.activeStreamAudioId,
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

  late PipService _pip;
  bool _pipSupported = false;

  late MediaKeysService _mediaKeys;
  late KeepAwakeService _keepAwake;

  /// Set when ⏮ / ⏭ is pressed while in PiP (Mac media keys), so the next
  /// episode reopens straight into the floating window. Expires so a failed
  /// stream load can't make a much later start jump into PiP unexpectedly.
  DateTime? _continueInPipUntil;

  /// ⏮ / ⏭ from PiP: the hand-back position is applied here, not resumed.
  bool _leavingPipForEpisode = false;

  /// Where the native PiP player stopped, saved as the old episode's progress
  /// (media_kit's own position may not have caught up with the seek yet).
  Duration? _progressPositionOverride;

  /// Shows the PiP button (once the platform has confirmed support).
  bool get pipSupported => _pipSupported;

  // Playback resources.
  Player? _player;
  VideoController? _video;
  final List<StreamSubscription> _subs = [];
  Timer? _progressTimer;
  String _lastLink = '';

  /// The video surface's controller while [PlayerPhase.playing].
  VideoController? get video => _video;

  /// The player, for the controls to observe (position, buffering, …).
  Player? get player => _player;

  // ---- transport (driven by the controls / keyboard) ----

  static const speeds = [0.5, 1.0, 1.5, 2.0];
  double _speed = 1.0;
  double get speed => _speed;

  Future<void> togglePlay() async => _player?.playOrPause();

  /// Seeks relative to now, clamped to the item.
  Future<void> seekBy(Duration delta) async {
    final p = _player;
    if (p == null) return;
    var target = p.state.position + delta;
    if (target < Duration.zero) target = Duration.zero;
    if (p.state.duration > Duration.zero && target > p.state.duration) target = p.state.duration;
    await p.seek(target);
    _updateNowPlaying();
  }

  Future<void> seekTo(Duration to) async {
    await _player?.seek(to);
    _updateNowPlaying();
  }

  /// Kept for the rest of the session's items (like iOS `currentSpeed`).
  Future<void> setSpeed(double rate) async {
    _speed = rate;
    await _player?.setRate(rate);
    _updateNowPlaying();
  }

  bool get isShow => args.episodes.isNotEmpty;
  String get contentLink => isShow ? args.episodes[state.episodeIndex].link : args.watchUrl;
  String get label => isShow ? '${args.title} — ${args.episodes[state.episodeIndex].label}' : args.title;
  bool get hasPrevious => isShow && state.episodeIndex > 0;
  bool get hasNext => isShow && state.episodeIndex < args.episodes.length - 1;
  bool get isDetecting => state.phase == PlayerPhase.detecting;
  int get episodesCount => args.episodes.length;

  /// Player top bar: "Episode 3 - Name" for shows, the title for movies (iOS).
  String get barTitle {
    if (!isShow) return args.title;
    final e = args.episodes[state.episodeIndex];
    return e.name.isEmpty ? e.number : '${e.number} - ${e.name}';
  }

  void previousEpisode() => goToEpisode(state.episodeIndex - 1);
  void nextEpisode() => goToEpisode(state.episodeIndex + 1);

  @override
  PlayerState build() {
    _progress = ref.read(progressRepositoryProvider);
    subtitleStyle = ref.read(settingsRepositoryProvider).subtitleStyle();
    _pip = ref.read(pipServiceProvider);
    // iOS / macOS: the native PiP player ended — continue here from its position.
    final handBack = _pip.handBacks.listen((b) async {
      final p = _player;
      final volume = _warmUpVolume;
      _warmUpVolume = null;
      if (p == null || _leavingPipForEpisode) {
        if (p != null && volume != null) await p.setVolume(volume);
        return;
      }
      // After a warm-up this is a short jump inside what's already buffered.
      await p.seek(b.position);
      if (volume != null) await p.setVolume(volume);
      if (b.playing) {
        await p.play();
      } else {
        await p.pause();
      }
    });
    _pip.onRestoring = _warmUpForHandBack;
    _pip.isSupported().then((v) {
      if (!ref.mounted || !v) return;
      _pipSupported = true;
      state = state.copyWith(); // rebuild so the PiP button appears
    });
    _keepAwake = ref.read(keepAwakeServiceProvider);
    _mediaKeys = ref.read(mediaKeysServiceProvider);
    final mediaKeys = _mediaKeys.keys.listen(_onMediaKey);
    // `state` doesn't exist yet inside build(): use the starting episode.
    _mediaKeys.activate(
      hasPrevious: isShow && args.episodeIndex > 0,
      hasNext: isShow && args.episodeIndex < args.episodes.length - 1,
    );
    ref.onDispose(() {
      handBack.cancel();
      if (_pip.onRestoring == _warmUpForHandBack) _pip.onRestoring = null;
      mediaKeys.cancel();
      _mediaKeys.deactivate();
      _pip.setAutoEnter(false);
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
    state = state.copyWith(
      phase: PlayerPhase.loadingServers,
      status: 'Loading servers…',
      servers: const [],
      dubs: const [],
      selectedDub: () => null,
    );
    try {
      final page = await ref.read(streamRepositoryProvider).watchPage(link);
      if (!ref.mounted || link != contentLink) return;
      state = state.copyWith(servers: page.servers);

      // Ukrainian dubs are looked up alongside; the Audio button appears when found.
      final dubsFuture = page.info == null
          ? Future.value(const <DubSource>[])
          : ref.read(dubRepositoryProvider).dubs(page.info!);
      dubsFuture.then((dubs) {
        if (ref.mounted && link == contentLink && dubs.isNotEmpty) state = state.copyWith(dubs: dubs);
      });

      // Picked a dub before → play it straight away when this item has one.
      final preferred = ref.read(settingsRepositoryProvider).preferredDub;
      if (preferred != null) {
        state = state.copyWith(status: 'Looking for Ukrainian audio…');
        final dubs = await dubsFuture.timeout(const Duration(seconds: 8), onTimeout: () => const []);
        if (!ref.mounted || link != contentLink) return;
        if (dubs.isNotEmpty) {
          state = state.copyWith(dubs: dubs);
          await _playDub(dubs.firstWhere((d) => d.name == preferred, orElse: () => dubs.first));
          return;
        }
      }

      if (page.servers.isEmpty) {
        state = state.copyWith(phase: PlayerPhase.failed, status: 'No streaming servers found for this title.');
        return;
      }
      _startServer(0);
    } catch (_) {
      if (ref.mounted && link == contentLink) {
        state = state.copyWith(phase: PlayerPhase.failed, status: 'Could not load the watch page.');
      }
    }
  }

  void retry() => _loadServers();

  /// User picked a server: start over from it. Servers carry the original
  /// audio, so this also means "Original".
  void selectServer(int index) {
    ref.read(settingsRepositoryProvider).setPreferredDub(null);
    state = state.copyWith(selectedDub: () => null);
    _failedServers.clear();
    _startServer(index);
  }

  // ------------------------------------------------------------------- audio

  /// Audio picker: a dub, or null for the original. Carries the position over
  /// (different releases line up to within a few seconds).
  Future<void> selectAudio(DubSource? dub) async {
    final at = _player?.state.position;
    await ref.read(settingsRepositoryProvider).setPreferredDub(dub?.name);
    if (dub != null) return _playDub(dub, startAt: at);
    state = state.copyWith(selectedDub: () => null);
    _startAtOverride = at;
    _failedServers.clear();
    _startServer(state.serverIndex);
  }

  /// One of the stream's own audio renditions — switched in place.
  Future<void> selectStreamAudio(AudioTrack track) async {
    await _player?.setAudioTrack(track);
    state = state.copyWith(activeStreamAudioId: () => track.id);
    await ref.read(settingsRepositoryProvider).setPreferredStreamAudioLanguage(track.language);
  }

  Future<void> _playDub(DubSource dub, {Duration? startAt}) async {
    _cancelDetection();
    await _releasePlayer();
    if (!ref.mounted) return;
    state = state.copyWith(selectedDub: () => dub);
    // The original's subtitles are timed to another release — none for dubs.
    await _startPlayback(
      dub.streamUrl,
      {'Referer': dub.referer, 'Origin': _origin(dub.referer), 'User-Agent': Config.userAgent},
      const [],
      startAt: startAt,
    );
  }

  /// `https://host` of a Referer (each dub site's embed host wants its own).
  static String _origin(String referer) {
    final u = Uri.tryParse(referer);
    return u == null || u.host.isEmpty ? referer : '${u.scheme}://${u.host}';
  }

  /// Position to start at instead of the saved resume point (audio switch).
  Duration? _startAtOverride;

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
      // Servers carry the original audio (also the fallback when a dub fails).
      selectedDub: () => null,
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
    state = state.copyWith(
      phase: PlayerPhase.failed,
      status: 'No playable stream found ($reason). Try another server.',
    );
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
    final refUri = Uri.parse(referer);
    final startAt = _startAtOverride;
    _startAtOverride = null;
    _startPlayback(
      _streams.first,
      {'Referer': referer, 'Origin': '${refUri.scheme}://${refUri.host}', 'User-Agent': Config.userAgent},
      _detectedSubs.values.toList(),
      startAt: startAt,
    );
  }

  // ---------------------------------------------------------------- playback

  Future<void> _startPlayback(
    String streamUrl,
    Map<String, String> headers,
    List<SubtitleInfo> subs, {
    Duration? startAt,
  }) async {
    final player = Player();
    _player = player;
    _streamUrl = streamUrl;
    _streamHeaders = headers;
    _video = VideoController(
      player,
      // Android: mpv's vo=gpu can't create an EGL context on the surface Flutter
      // (Impeller) hands out — video stays black. MediaCodec renders into it directly.
      configuration: defaultTargetPlatform == TargetPlatform.android
          ? const VideoControllerConfiguration(vo: 'mediacodec_embed', hwdec: 'mediacodec')
          : const VideoControllerConfiguration(),
    );
    final link = contentLink;
    _lastLink = link;

    state = state.copyWith(
      phase: PlayerPhase.playing,
      subtitles: [
        for (var i = 0; i < subs.length; i++)
          SubtitleInfo(subs[i].url, subs[i].label.isNotEmpty ? subs[i].label : 'Track ${i + 1}', subs[i].language),
      ],
      activeSubtitle: () => null,
      streamAudioTracks: const [],
      activeStreamAudioId: () => null,
    );

    final resumeAt = startAt ?? _progress.position(link);
    var resumed = false;
    _subs.addAll([
      player.stream.duration.listen((d) async {
        _updateNowPlaying();
        if (resumed || d <= Duration.zero) return;
        resumed = true;
        final resumes = resumeAt != null;
        // ⏮ / ⏭ was pressed in PiP: carry on in the floating window.
        final until = _continueInPipUntil;
        _continueInPipUntil = null;
        if (until != null && DateTime.now().isBefore(until) && ref.mounted && _player == player) {
          await enterPip(at: resumes ? resumeAt : null);
        }
      }),
      // Several audio renditions in one stream → offer them in the Audio picker
      // and re-apply the language picked last time.
      player.stream.tracks.listen((tracks) {
        final audio = tracks.audio.where((t) => t.id != 'auto' && t.id != 'no').toList();
        if (audio.length < 2 || !ref.mounted || _player != player) return;
        final first = state.streamAudioTracks.isEmpty;
        state = state.copyWith(streamAudioTracks: audio, activeStreamAudioId: () => player.state.track.audio.id);
        final lang = ref.read(settingsRepositoryProvider).preferredStreamAudioLanguage;
        final match = audio.where((t) => t.language != null && t.language == lang).firstOrNull;
        if (first && match != null) selectStreamAudio(match);
      }),
      // mpv also reports non-fatal errors (e.g. "no audio device" — the video
      // still plays). Only a stream that never loaded counts as a failure:
      // give it a moment, then fall over to the next server if it has no
      // duration and hasn't played.
      player.stream.error.listen((e) {
        debugPrint('[player] error: $e');
        Future.delayed(const Duration(seconds: 3), () {
          final dead = player.state.duration == Duration.zero && player.state.position == Duration.zero;
          if (ref.mounted && _player == player && dead) _serverFailed('player error');
        });
      }),
      player.stream.position.listen((pos) {
        if (pos >= WatchedRepository.threshold) ref.read(watchedProvider.notifier).markWatched(link);
      }),
      // While playing, leaving the app goes to PiP with the video's aspect ratio.
      player.stream.playing.listen((playing) {
        if (_player == player) _keepAwake.set(playing);
        _updateAutoPip(player, playing);
        _updateNowPlaying();
      }),
      player.stream.width.listen((_) => _updateAutoPip(player, player.state.playing)),
      player.stream.completed.listen((done) {
        if (done && hasNext) goToEpisode(state.episodeIndex + 1);
      }),
    ]);
    _progressTimer = Timer.periodic(const Duration(seconds: 10), (_) => _saveProgress());

    // Resume via mpv's `start` rather than a seek once the duration is known: on
    // Android media_kit re-seeks to the then-current position when the video
    // surface attaches, which could undo that seek and restart from 0.
    await player.open(Media(streamUrl, httpHeaders: headers, start: resumeAt));
    if (_speed != 1.0) await player.setRate(_speed);

    // "Show subtitles automatically": English if there is one, else the first track.
    final tracks = state.subtitles;
    if (subtitleStyle.enabledByDefault && tracks.isNotEmpty && _player == player) {
      final english = tracks.where(
        (t) => t.label.toLowerCase().contains('english') || t.language.toLowerCase().startsWith('en'),
      );
      await selectSubtitle(english.firstOrNull ?? tracks.first);
    }
  }

  void goToEpisode(int index) {
    if (!isShow || index < 0 || index >= args.episodes.length) return;
    _saveProgress();
    state = state.copyWith(episodeIndex: index);
    _updateNowPlaying();
    _loadServers();
  }

  // -------------------------------------------------------------- media keys

  void _onMediaKey(MediaKey key) {
    final p = _player;
    switch (key) {
      case MediaKey.togglePlayPause:
        togglePlay();
      case MediaKey.play:
        if (p != null && !p.state.playing) p.play();
      case MediaKey.pause:
        p?.pause();
      case MediaKey.previous:
        if (hasPrevious) _episodeFromMediaKey(state.episodeIndex - 1);
      case MediaKey.next:
        if (hasNext) _episodeFromMediaKey(state.episodeIndex + 1);
    }
  }

  /// ⏮ / ⏭. In PiP the floating window closes first (the next episode's PiP
  /// can only start from a visible window, so the app comes back), its
  /// position is saved for this episode, and the next one goes straight
  /// back into PiP once it loads — which collapses the app again.
  Future<void> _episodeFromMediaKey(int index) async {
    if (PipService.isHandOff && _pip.inPip) {
      _continueInPipUntil = DateTime.now().add(const Duration(seconds: 60));
      _leavingPipForEpisode = true;
      final handBack = _pip.handBacks.first
          .then<PipHandBack?>((b) => b)
          .timeout(const Duration(seconds: 3), onTimeout: () => null);
      await _pip.exit();
      final b = await handBack;
      _leavingPipForEpisode = false;
      if (!ref.mounted) return;
      if (b != null) _progressPositionOverride = b.position;
    }
    goToEpisode(index);
  }

  /// Now Playing info for the Mac media keys (no-op elsewhere).
  void _updateNowPlaying() {
    if (!MediaKeysService.supported || !ref.mounted) return;
    final p = _player;
    _mediaKeys.update(
      title: label,
      position: p?.state.position ?? Duration.zero,
      duration: p?.state.duration ?? Duration.zero,
      playing: p?.state.playing ?? false,
      rate: _speed,
      hasPrevious: hasPrevious,
      hasNext: hasNext,
    );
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
      _progressPositionOverride ?? p.state.position,
      p.state.duration,
      title: isShow ? '' : args.title,
      thumbnail: isShow ? '' : args.thumbnail,
      contentType: isShow ? '' : 'Movie',
      force: force,
    );
  }

  void _updateAutoPip(Player player, bool playing) {
    if (!_pipSupported || _player != player) return;
    _pip.setAutoEnter(playing, width: player.state.width, height: player.state.height);
  }

  /// Leaves PiP (Windows mini player → full window; iOS / macOS → in-app).
  Future<void> exitPip() => _pip.exit();

  /// The stream playing now (for the iOS / macOS PiP hand-off).
  String? _streamUrl;
  Map<String, String> _streamHeaders = const {};

  /// The PiP button. iOS / macOS: media_kit pauses and a native player takes
  /// over in the PiP window; on failure playback simply continues here.
  /// [at] overrides the current position (right after a seek it may lag).
  Future<void> enterPip({Duration? at}) async {
    final p = _player;
    if (p == null) return;
    if (!PipService.isHandOff) {
      await _pip.enter(width: p.state.width, height: p.state.height);
      return;
    }
    final url = _streamUrl;
    // Opening the stream natively takes a few seconds: further clicks would
    // only restart it, so they're ignored while the button shows a spinner.
    if (url == null || _pipStarting) return;
    _setPipStarting(true);
    try {
      // This player keeps playing while the native one opens the stream
      // (pausing first froze the picture meanwhile). The native one starts
      // muted and jumps to this one's position once PiP shows.
      final ok = await _pip.enter(
        source: PipSource(url: url, headers: _streamHeaders, position: at ?? p.state.position, rate: _speed),
      );
      if (!ok || _player != p) return;
      final now = p.state.position;
      final playing = p.state.playing;
      await p.pause();
      await _pip.syncStarted(now, playing: playing);
    } finally {
      _setPipStarting(false);
    }
  }

  /// iOS / macOS: PiP was asked for and the native player is still opening.
  bool get pipStarting => _pipStarting;
  bool _pipStarting = false;

  void _setPipStarting(bool v) {
    _pipStarting = v;
    if (ref.mounted) state = state.copyWith(); // the PiP button shows a spinner
  }

  /// Volume to put back once a PiP hand-back warm-up is over.
  double? _warmUpVolume;

  /// PiP is about to animate back into the app: get this player — paused since
  /// PiP started — buffering at the native player's position, muted, so the
  /// window shows a moving picture right away instead of a frame from when PiP
  /// began. The native player keeps playing until this returns; the final
  /// position then comes via `handBacks`.
  Future<void> _warmUpForHandBack(Duration position) async {
    final p = _player;
    if (p == null || _leavingPipForEpisode || _warmUpVolume != null) return;
    _warmUpVolume = p.state.volume;
    await p.setVolume(0);
    await p.seek(position);
    await p.play();
    // Ready = no longer buffering and the position has moved past the seek.
    final deadline = DateTime.now().add(const Duration(seconds: 6));
    while (DateTime.now().isBefore(deadline) && _player == p) {
      final s = p.state;
      if (!s.buffering && s.position > position) break;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }

  Future<void> _releasePlayer() async {
    _pip.setAutoEnter(false);
    _keepAwake.set(false);
    _saveProgress(force: true);
    _progressTimer?.cancel();
    _progressTimer = null;
    _progressPositionOverride = null;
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
final playerViewModelProvider = NotifierProvider.autoDispose.family<PlayerViewModel, PlayerState, PlayerArgs>(
  PlayerViewModel.new,
);
