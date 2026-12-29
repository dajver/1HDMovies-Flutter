import AVKit
import Cocoa
import FlutterMacOS
import MediaPlayer

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    PipBridge.shared.attach(messenger: flutterViewController.engine.binaryMessenger, host: flutterViewController.view)
    MediaKeysBridge.shared.attach(messenger: flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }
}

/// Picture in Picture for the player (channel "onehd/pip") — same hand-off as
/// on iOS: media_kit's current stream (URL + headers), position and speed move
/// to a native AVPlayer shown in the system PiP window; when PiP ends the
/// position / playing state go back to Dart ("pipStopped").
///
/// Like the native app (`AppCollapse`), the floating window replaces the app:
/// starting PiP minimises the main window (hides the app when it's full
/// screen, which can't be minimised); expanding PiP brings it back before the
/// video animates into it; closing PiP with its ✕ brings it back too and
/// carries on playing in the main window. Bringing the app back by hand
/// (Dock icon, ⌘-Tab, unhide) while in PiP moves the video back as well.
final class PipBridge: NSObject, AVPictureInPictureControllerDelegate {
  static let shared = PipBridge()

  private var channel: FlutterMethodChannel?
  private weak var host: NSView?
  private var player: AVPlayer?
  private var layerView: NSView?
  private var pip: AVPictureInPictureController?
  private var possibleObservation: NSKeyValueObservation?
  private var rateObservation: NSKeyValueObservation?
  private var pendingStart: FlutterResult?
  /// Playback speed handed over from Dart.
  private var rate: Float = 1
  /// When PiP started — app-return events right after it are our own
  /// collapse settling, not the user.
  private var pipStartedAt: Date?
  private var appReturnObservers: [NSObjectProtocol] = []

  /// The video is in the floating window right now.
  var isActive: Bool { pip?.isPictureInPictureActive == true }

  /// Media keys while in PiP drive the PiP player directly. `play` nil = toggle.
  func setPlaying(_ play: Bool?) {
    guard let player, isActive else { return }
    let playing = player.rate > 0
    if play ?? !playing { player.play() } else { player.pause() }
  }

  /// What the PiP player is doing, for the Now Playing info.
  var playback: (position: Double, duration: Double, playing: Bool, rate: Double)? {
    guard let player, isActive else { return nil }
    let position = player.currentTime().seconds
    let duration = player.currentItem?.duration.seconds ?? 0
    return (position.isFinite ? position : 0, duration.isFinite ? duration : 0,
            player.rate > 0, Double(player.rate))
  }

  /// We minimised / hid the app for the current PiP session.
  private var collapsed = false
  private var hidApp = false
  /// PiP is ending by expanding back into the app (or the app stopped it),
  /// as opposed to the floating window's ✕.
  private var restoring = false

  func attach(messenger: FlutterBinaryMessenger, host: NSView) {
    self.host = host
    let channel = FlutterMethodChannel(name: "onehd/pip", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in self?.handle(call, result) }
    self.channel = channel
    observeAppReturn()
  }

  /// AppKit posts these when the app's window comes back (Dock click, ⌘-Tab,
  /// unhide). Any of them while in PiP → back into the app's window.
  private func observeAppReturn() {
    let center = NotificationCenter.default
    appReturnObservers = [
      NSWindow.didDeminiaturizeNotification,
      NSApplication.didUnhideNotification,
      NSApplication.didBecomeActiveNotification,
    ].map { name in
      center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
        self?.restoreOnAppReturn()
      }
    }
  }

  private func restoreOnAppReturn() {
    guard isActive, !restoring,
          let started = pipStartedAt, Date().timeIntervalSince(started) > 1.5 else { return }
    // Goes through the restore callback, so playback carries on in the window.
    restoring = true
    pip?.stopPictureInPicture()
  }

  private func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    switch call.method {
    case "isSupported":
      result(AVPictureInPictureController.isPictureInPictureSupported())
    case "start":
      guard let args = call.arguments as? [String: Any],
            let urlString = args["url"] as? String, let url = URL(string: urlString) else {
        result(false); return
      }
      start(url: url,
            headers: args["headers"] as? [String: String] ?? [:],
            position: args["position"] as? Double ?? 0,
            rate: Float(args["rate"] as? Double ?? 1),
            result: result)
    case "sync":
      // Dart's player kept playing while this one loaded (muted): catch up.
      let args = call.arguments as? [String: Any]
      sync(to: args?["position"] as? Double, playing: args?["playing"] as? Bool ?? true)
      result(nil)
    case "stop":
      restoring = true
      pip?.stopPictureInPicture()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func start(url: URL, headers: [String: String], position: Double, rate: Float, result: @escaping FlutterResult) {
    cleanup()
    guard let host else { result(false); return }

    let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
    let player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
    // The layer must be in the window for PiP; a 2×2 pt view is enough.
    let view = NSView(frame: NSRect(x: 0, y: 0, width: 2, height: 2))
    view.wantsLayer = true
    let layer = AVPlayerLayer(player: player)
    layer.frame = view.bounds
    view.layer?.addSublayer(layer)
    host.addSubview(view)

    guard let pip = AVPictureInPictureController(playerLayer: layer) else {
      view.removeFromSuperview(); result(false); return
    }
    pip.delegate = self
    self.player = player
    self.layerView = view
    self.pip = pip
    self.pendingStart = result

    // Nearest keyframe is enough (an exact HLS seek costs seconds): Dart's
    // "sync" sets the precise position once PiP shows. (Don't turn off
    // automaticallyWaitsToMinimizeStalling: then a stall *pauses* the player.)
    self.rate = rate
    player.seek(to: CMTime(seconds: position, preferredTimescale: 600),
                toleranceBefore: CMTime(seconds: 5, preferredTimescale: 600),
                toleranceAfter: CMTime(seconds: 5, preferredTimescale: 600))
    // Muted until Dart hands over ("sync"): its player keeps playing in the
    // window until the floating one shows, so the picture never stalls.
    player.isMuted = true
    player.playImmediately(atRate: rate)

    possibleObservation = pip.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] controller, _ in
      guard controller.isPictureInPicturePossible else { return }
      self?.possibleObservation = nil
      DispatchQueue.main.async { controller.startPictureInPicture() }
    }
    // The PiP window's own play / pause → keep Now Playing in step.
    rateObservation = player.observe(\.rate, options: [.new]) { _, _ in
      DispatchQueue.main.async { MediaKeysBridge.shared.refreshFromPiP() }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self, weak player] in
      guard let self, let player, self.player === player, let pending = self.pendingStart else { return }
      self.pendingStart = nil
      pending(false)
      self.cleanup()
    }
  }

  /// Jumps to where Dart's player got to and unmutes. A few seconds forward —
  /// usually already buffered, since this player has been loading from the
  /// hand-off position.
  private func sync(to position: Double?, playing: Bool) {
    guard let player else { return }
    if let position, position.isFinite {
      player.seek(to: CMTime(seconds: position, preferredTimescale: 600),
                  toleranceBefore: CMTime(seconds: 0.2, preferredTimescale: 600),
                  toleranceAfter: CMTime(seconds: 0.2, preferredTimescale: 600))
    }
    player.isMuted = false
    // Carry on in the floating window if the app's player was playing.
    if playing { player.playImmediately(atRate: rate) } else { player.pause() }
  }

  private func cleanup() {
    // A start still in progress (superseded or failed) must not leave Dart waiting.
    pendingStart?(false)
    pendingStart = nil
    possibleObservation = nil
    rateObservation = nil
    pipStartedAt = nil
    player?.pause()
    player = nil
    pip = nil
    layerView?.removeFromSuperview()
    layerView = nil
  }

  func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
    pendingStart?(true)
    pendingStart = nil
    restoring = false
    pipStartedAt = Date()
    collapse()
    // Safety net: never stay silent if Dart's "sync" doesn't come.
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self, weak player] in
      guard let self, let player, player === self.player, player.isMuted else { return }
      player.isMuted = false
    }
    channel?.invokeMethod("pipChanged", arguments: true)
    MediaKeysBridge.shared.refreshFromPiP()
  }

  /// Gets the app out of the way of the floating window.
  private func collapse() {
    guard let window = host?.window, window.isVisible else { return }
    if window.styleMask.contains(.fullScreen) {
      NSApp.hide(nil)
      hidApp = true
    } else {
      window.miniaturize(nil)
    }
    collapsed = true
  }

  private func reopen() {
    guard collapsed else { return }
    collapsed = false
    if hidApp {
      NSApp.unhide(nil)
      hidApp = false
    }
    guard let window = host?.window else { return }
    NSApp.activate(ignoringOtherApps: true)
    if window.isMiniaturized {
      // makeKeyAndOrderFront on a minimised window waits for the whole Dock
      // animation on the main thread; deminiaturize animates asynchronously
      // and makes it key when done.
      window.deminiaturize(nil)
    } else {
      window.makeKeyAndOrderFront(nil)
    }
  }

  func pictureInPictureController(_ controller: AVPictureInPictureController,
                                  failedToStartPictureInPictureWithError error: Error) {
    pendingStart?(false)
    pendingStart = nil
    cleanup()
  }

  func pictureInPictureController(_ controller: AVPictureInPictureController,
                                  restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
    // Bring the window back before the video animates into it.
    restoring = true
    reopen()
    // Dart's player has been paused since PiP started; give it a moment to
    // buffer at this position (muted) while this one keeps playing, so the
    // window doesn't show a stale frame for seconds after the hand-back.
    var finished = false
    let finish = {
      guard !finished else { return }
      finished = true
      completionHandler(true)
    }
    let seconds = player?.currentTime().seconds ?? 0
    channel?.invokeMethod("pipRestoring", arguments: ["position": seconds.isFinite ? seconds : 0]) { _ in finish() }
    DispatchQueue.main.asyncAfter(deadline: .now() + 7, execute: finish)
  }

  func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
    let seconds = player?.currentTime().seconds ?? 0
    // The floating window's ✕ pauses playback and would leave the app
    // minimised: bring it back and carry on playing in the main window.
    let closedFromPiPWindow = !restoring
    let wasCollapsed = collapsed
    reopen()
    let playing = (closedFromPiPWindow && wasCollapsed) || (player?.rate ?? 0) > 0
    restoring = false
    channel?.invokeMethod("pipStopped", arguments: ["position": seconds.isFinite ? seconds : 0, "playing": playing])
    channel?.invokeMethod("pipChanged", arguments: false)
    cleanup()
  }
}

/// Mac media keys (F7 / F8 / F9 or a keyboard's ⏮ ⏯ ⏭) for the player
/// (channel "onehd/media_keys") — the native app's `setupMediaKeys`. macOS only
/// routes media keys to an app that registers `MPRemoteCommandCenter` targets
/// and publishes Now Playing info. ⏯ works even when the app isn't focused;
/// in PiP it drives the PiP player here (Dart's player is paused then).
/// ⏮ / ⏭ go to Dart, which switches episode (continuing in PiP if needed).
final class MediaKeysBridge {
  static let shared = MediaKeysBridge()

  private var channel: FlutterMethodChannel?
  private var targets: [(MPRemoteCommand, Any)] = []
  /// Last info from Dart — the title / episode flags outlive a PiP session.
  private var title = ""

  func attach(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "onehd/media_keys", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { result(nil); return }
      let args = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "activate":
        self.activate()
        self.setEpisodeKeys(args)
      case "update":
        self.setEpisodeKeys(args)
        self.title = args["title"] as? String ?? ""
        // In PiP the native player is the one playing.
        if PipBridge.shared.isActive {
          self.refreshFromPiP()
        } else {
          self.publish(position: args["position"] as? Double ?? 0,
                       duration: args["duration"] as? Double ?? 0,
                       playing: args["playing"] as? Bool ?? false,
                       rate: args["rate"] as? Double ?? 1)
        }
      case "deactivate":
        self.deactivate()
      default:
        result(FlutterMethodNotImplemented); return
      }
      result(nil)
    }
    self.channel = channel
  }

  private func activate() {
    guard targets.isEmpty else { return }
    let center = MPRemoteCommandCenter.shared()
    func add(_ command: MPRemoteCommand, _ action: @escaping (MediaKeysBridge) -> Void) {
      command.isEnabled = true
      let token = command.addTarget { [weak self] _ in
        guard let self else { return .commandFailed }
        action(self)
        return .success
      }
      targets.append((command, token))
    }
    add(center.togglePlayPauseCommand) { $0.playback(nil, "togglePlayPause") }
    add(center.playCommand) { $0.playback(true, "play") }
    add(center.pauseCommand) { $0.playback(false, "pause") }
    add(center.previousTrackCommand) { $0.send("previous") }
    add(center.nextTrackCommand) { $0.send("next") }
  }

  private func setEpisodeKeys(_ args: [String: Any]) {
    guard !targets.isEmpty else { return }
    let center = MPRemoteCommandCenter.shared()
    center.previousTrackCommand.isEnabled = args["hasPrevious"] as? Bool ?? false
    center.nextTrackCommand.isEnabled = args["hasNext"] as? Bool ?? false
  }

  private func deactivate() {
    targets.forEach { command, token in command.removeTarget(token) }
    targets = []
    let center = MPRemoteCommandCenter.shared()
    center.previousTrackCommand.isEnabled = false
    center.nextTrackCommand.isEnabled = false
    MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    MPNowPlayingInfoCenter.default().playbackState = .stopped
  }

  private func playback(_ play: Bool?, _ command: String) {
    if PipBridge.shared.isActive {
      PipBridge.shared.setPlaying(play)
      refreshFromPiP()
    } else {
      send(command)
    }
  }

  private func send(_ command: String) {
    channel?.invokeMethod("command", arguments: command)
  }

  /// Now Playing from the PiP player (its own controls can pause it too).
  func refreshFromPiP() {
    guard !targets.isEmpty, let p = PipBridge.shared.playback else { return }
    publish(position: p.position, duration: p.duration, playing: p.playing, rate: p.playing ? p.rate : 1)
  }

  private func publish(position: Double, duration: Double, playing: Bool, rate: Double) {
    guard !targets.isEmpty else { return }
    var info: [String: Any] = [
      MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
      MPNowPlayingInfoPropertyPlaybackRate: playing ? rate : 0.0,
      MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
    ]
    if !title.isEmpty { info[MPMediaItemPropertyTitle] = title }
    if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
    MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    MPNowPlayingInfoCenter.default().playbackState = playing ? .playing : .paused
  }
}
