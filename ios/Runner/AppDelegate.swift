import AVKit
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "OneHdPip") {
      PipBridge.shared.attach(messenger: registrar.messenger())
    }
  }
}

final class PipBridge: NSObject, AVPictureInPictureControllerDelegate {
  static let shared = PipBridge()

  private var channel: FlutterMethodChannel?
  private var player: AVPlayer?
  private var hostView: UIView?
  private var pip: AVPictureInPictureController?
  private var possibleObservation: NSKeyValueObservation?
  private var pendingStart: FlutterResult?
  private var rate: Float = 1

  func attach(messenger: FlutterBinaryMessenger) {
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
    case "sync":
      let args = call.arguments as? [String: Any]
      sync(to: args?["position"] as? Double, playing: args?["playing"] as? Bool ?? true)
      result(nil)
    case "stop":
      pip?.stopPictureInPicture()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func start(url: URL, headers: [String: String], position: Double, rate: Float, result: @escaping FlutterResult) {
    cleanup()
    try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
    try? AVAudioSession.sharedInstance().setActive(true)

    guard let window = UIApplication.shared.connectedScenes
      .compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first,
      let root = window.rootViewController?.view else { result(false); return }

    let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
    let player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
    let host = UIView(frame: CGRect(x: 0, y: 0, width: 2, height: 2))
    host.isUserInteractionEnabled = false
    let layer = AVPlayerLayer(player: player)
    layer.frame = host.bounds
    host.layer.addSublayer(layer)
    root.addSubview(host)

    guard let pip = AVPictureInPictureController(playerLayer: layer) else {
      host.removeFromSuperview(); result(false); return
    }
    pip.delegate = self
    self.player = player
    self.hostView = host
    self.pip = pip
    self.pendingStart = result

    self.rate = rate
    player.seek(to: CMTime(seconds: position, preferredTimescale: 600),
                toleranceBefore: CMTime(seconds: 5, preferredTimescale: 600),
                toleranceAfter: CMTime(seconds: 5, preferredTimescale: 600))
    player.isMuted = true
    player.playImmediately(atRate: rate)

    possibleObservation = pip.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] controller, _ in
      guard controller.isPictureInPicturePossible else { return }
      self?.possibleObservation = nil
      DispatchQueue.main.async { controller.startPictureInPicture() }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self, weak player] in
      guard let self, let player, self.player === player, let pending = self.pendingStart else { return }
      self.pendingStart = nil
      pending(false)
      self.cleanup()
    }
  }

  private func sync(to position: Double?, playing: Bool) {
    guard let player else { return }
    if let position, position.isFinite {
      player.seek(to: CMTime(seconds: position, preferredTimescale: 600),
                  toleranceBefore: CMTime(seconds: 0.2, preferredTimescale: 600),
                  toleranceAfter: CMTime(seconds: 0.2, preferredTimescale: 600))
    }
    player.isMuted = false
    if playing { player.playImmediately(atRate: rate) } else { player.pause() }
  }

  private func cleanup() {
    pendingStart?(false)
    pendingStart = nil
    possibleObservation = nil
    player?.pause()
    player = nil
    pip = nil
    hostView?.removeFromSuperview()
    hostView = nil
  }

  func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
    pendingStart?(true)
    pendingStart = nil
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self, weak player] in
      guard let self, let player, player === self.player, player.isMuted else { return }
      player.isMuted = false
    }
    channel?.invokeMethod("pipChanged", arguments: true)
    if UIApplication.shared.applicationState == .active {
      UIApplication.shared.perform(NSSelectorFromString("suspend"))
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
    let playing = (player?.rate ?? 0) > 0
    channel?.invokeMethod("pipStopped", arguments: ["position": seconds.isFinite ? seconds : 0, "playing": playing])
    channel?.invokeMethod("pipChanged", arguments: false)
    cleanup()
  }
}
