import AVKit
import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    PipBridge.shared.attach(messenger: flutterViewController.engine.binaryMessenger, host: flutterViewController.view)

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
/// carries on playing in the main window.
final class PipBridge: NSObject, AVPictureInPictureControllerDelegate {
  static let shared = PipBridge()

  private var channel: FlutterMethodChannel?
  private weak var host: NSView?
  private var player: AVPlayer?
  private var layerView: NSView?
  private var pip: AVPictureInPictureController?
  private var possibleObservation: NSKeyValueObservation?
  private var pendingStart: FlutterResult?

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

    player.seek(to: CMTime(seconds: position, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    player.playImmediately(atRate: rate)

    possibleObservation = pip.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] controller, _ in
      guard controller.isPictureInPicturePossible else { return }
      self?.possibleObservation = nil
      DispatchQueue.main.async { controller.startPictureInPicture() }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
      guard let self, let pending = self.pendingStart else { return }
      self.pendingStart = nil
      pending(false)
      self.cleanup()
    }
  }

  private func cleanup() {
    possibleObservation = nil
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
    collapse()
    channel?.invokeMethod("pipChanged", arguments: true)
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
    host?.window?.deminiaturize(nil)
    NSApp.activate(ignoringOtherApps: true)
    host?.window?.makeKeyAndOrderFront(nil)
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
    completionHandler(true)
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
