import AVFoundation
import AVKit
import UIKit

// Only the Flutter message transport is substituted. All AVKit setup, delegates,
// scene observers, frame submission and playback state come from the production plugin.
public typealias FlutterResult = (Any?) -> Void
public let FlutterMethodNotImplemented = NSObject()
public struct FlutterMethodCall {
  let method: String
  let arguments: Any?
}
public final class FlutterPluginRegistrar {
  weak var viewController: UIViewController?
  func messenger() -> Int { 0 }
}
public final class FlutterMethodChannel {
  static var receive: ((FlutterMethodCall, @escaping FlutterResult) -> Void)?
  static var event: ((String) -> Void)?
  init(name: String, binaryMessenger: Int) {}
  func setMethodCallHandler(_ callback: @escaping (FlutterMethodCall, @escaping FlutterResult) -> Void) {
    Self.receive = callback
  }
  func invokeMethod(_ method: String, arguments: Any?) {
    let state = (arguments as? [String: Any])?["state"] as? String ?? ""
    Self.event?("\(method) \(state)")
  }
  static func call(_ method: String, _ args: [String: Any] = [:], done: @escaping FlutterResult = { _ in }) {
    receive?(FlutterMethodCall(method: method, arguments: args), done)
  }
}

@main final class AppDelegate: UIResponder, UIApplicationDelegate {}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate, IosPipFrameSource {
  var window: UIWindow?
  private let registrar = FlutterPluginRegistrar()
  private var pip: IosPipManager!
  private var audio: AVAudioPlayer!
  private var timer: Timer?
  private var frames: [CVPixelBuffer] = []
  private let label = UILabel()
  private let report = FileManager.default.temporaryDirectory.appendingPathComponent("events.txt")
  private var count = 0
  private let started = Date()
  private func log(_ s: String) {
    label.text = s
    let old = (try? String(contentsOf: report)) ?? ""
    try? (old + "\(Date()) \(s)\n").write(to: report, atomically: true, encoding: .utf8)
    NSLog("HOME-PIP: %@", s)
  }
  func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
    guard let ws = scene as? UIWindowScene else { return }
    let window = UIWindow(windowScene: ws)
    let root = UIViewController()
    root.view.backgroundColor = .black
    label.frame = CGRect(x: 15, y: 200, width: 390, height: 80)
    label.textColor = .white
    label.isAccessibilityElement = true
    label.accessibilityIdentifier = "status"
    root.view.addSubview(label)
    window.rootViewController = root
    self.window = window
    window.makeKeyAndVisible()
    registrar.viewController = root
    pip = IosPipManager(registrar: registrar)
    pip.frameSource = self
    FlutterMethodChannel.event = { [weak self] event in self?.log(event) }
    for color: UInt8 in [64, 215] {
      var buf: CVPixelBuffer?
      let attr = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
      precondition(CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_32BGRA, attr, &buf) == kCVReturnSuccess)
      let b = buf!
      CVPixelBufferLockBaseAddress(b, [])
      memset(CVPixelBufferGetBaseAddress(b)!, Int32(color), CVPixelBufferGetBytesPerRow(b) * 180)
      CVPixelBufferUnlockBaseAddress(b, [])
      frames.append(b)
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.configure() }
  }
  private func configure() {
    FlutterMethodChannel.call("isSupported") { supported in
      guard supported as? Bool == true else { self.log("unsupported"); return }
      self.audio = try! AVAudioPlayer(contentsOf: Bundle.main.url(forResource: "tone", withExtension: "wav")!)
      self.audio.numberOfLoops = -1
      FlutterMethodChannel.call("setup", ["autoEnterEnabled": true]) { ok in
        guard ok as? Bool == true else { self.log("setup failed"); return }
        precondition(self.audio.play())
        self.timer = Timer.scheduledTimer(withTimeInterval: 1.0/24, repeats: true) { [weak self] _ in self?.frame() }
        self.log("playing")
      }
    }
  }
  private func frame() {
    count += 1
    pip.enqueuePixelBuffer(frames[(count / 12) % 2])
    if count % 6 == 1 {
      FlutterMethodChannel.call("updatePlaybackState", ["playing": true, "durationSeconds": 300, "positionSeconds": Date().timeIntervalSince(started), "rate": 1.0])
    }
  }
  func sceneWillResignActive(_ scene: UIScene) { log("scene inactive") }
  func sceneDidEnterBackground(_ scene: UIScene) { log("scene background") }
  func pipRequestFrame() { pip.enqueuePixelBuffer(frames[0]) }
  func pipWillStart() { log("will start") }
  func pipDidStop() { log("did stop") }
  func pipDidChangeRenderSize(_ size: CGSize) {}
}
