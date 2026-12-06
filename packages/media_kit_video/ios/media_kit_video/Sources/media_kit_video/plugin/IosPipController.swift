import AVFoundation
import AVKit
import CoreMedia
import CoreVideo
import Flutter
import UIKit

public protocol IosPipFrameSource: AnyObject {
  func pipWillStart()
  func pipDidStop()
  func pipDidChangeRenderSize(_ size: CGSize)
  func pipRequestFrame()
}

public final class IosPipManager: NSObject {
  private static let CHANNEL_NAME = "com.alexmercerind/media_kit_video_pip"

  private let channel: FlutterMethodChannel
  private var impl: AnyObject?

  public weak var frameSource: IosPipFrameSource? {
    didSet {
      if #available(iOS 15.0, *) {
        (impl as? IosPipControllerImpl)?.frameSource = frameSource
      }
    }
  }

  public var isArmed: Bool {
    if #available(iOS 15.0, *) {
      return (impl as? IosPipControllerImpl)?.isArmed ?? false
    }
    return false
  }

  public var isPreparingAutomaticStart: Bool {
    if #available(iOS 15.0, *) {
      return (impl as? IosPipControllerImpl)?.isPreparingAutomaticStart ?? false
    }
    return false
  }

  public var isActive: Bool {
    if #available(iOS 15.0, *) {
      return (impl as? IosPipControllerImpl)?.isActive ?? false
    }
    return false
  }

  public init(registrar: FlutterPluginRegistrar) {
    channel = FlutterMethodChannel(
      name: IosPipManager.CHANNEL_NAME,
      binaryMessenger: registrar.messenger()
    )
    super.init()

    if #available(iOS 15.0, *) {
      impl = IosPipControllerImpl(channel: channel) {
        if let window = registrar.viewController?.viewIfLoaded?.window { return window }
        return UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
          .first { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive }?.keyWindow
      }
    }

    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
  }

  public func enqueuePixelBuffer(_ pixelBuffer: CVPixelBuffer) {
    if #available(iOS 15.0, *) {
      (impl as? IosPipControllerImpl)?.enqueuePixelBuffer(pixelBuffer)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard #available(iOS 15.0, *), let controller = impl as? IosPipControllerImpl else {
      switch call.method {
      case "isSupported", "isAutoEnterSupported", "setup", "start":
        result(false)
      case "disableAutoEnter", "stop", "updatePlaybackState", "dispose":
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
      return
    }

    switch call.method {
    case "isSupported":
      result(controller.isSupported())

    case "isAutoEnterSupported":
      result(controller.isAutoEnterSupported())

    case "setup":
      let args = call.arguments as? [String: Any]
      let autoEnterEnabled = (args?["autoEnterEnabled"] as? NSNumber)?.boolValue ?? false
      DispatchQueue.main.async {
        let ok = controller.setup(autoEnterEnabled: autoEnterEnabled)
        result(ok)
      }

    case "disableAutoEnter":
      DispatchQueue.main.async {
        controller.disableAutoEnter()
        result(nil)
      }

    case "start":
      DispatchQueue.main.async {
        controller.start { ok in
          result(ok)
        }
      }

    case "stop":
      DispatchQueue.main.async {
        controller.stop()
        result(nil)
      }

    case "updatePlaybackState":
      let args = call.arguments as? [String: Any]
      let playing = (args?["playing"] as? NSNumber)?.boolValue ?? false
      let positionSeconds = (args?["positionSeconds"] as? NSNumber)?.doubleValue ?? 0.0
      let durationSeconds = (args?["durationSeconds"] as? NSNumber)?.doubleValue ?? 0.0
      let rate = (args?["rate"] as? NSNumber)?.doubleValue ?? 1.0
      DispatchQueue.main.async {
        controller.updatePlaybackState(
          playing: playing,
          positionSeconds: positionSeconds,
          durationSeconds: durationSeconds,
          rate: rate
        )
        result(nil)
      }

    case "dispose":
      DispatchQueue.main.async {
        controller.dispose()
        result(nil)
      }

    default:
      result(FlutterMethodNotImplemented)
    }
  }
}

@available(iOS 15.0, *)
private final class PipSampleBufferView: UIView {
  override class var layerClass: AnyClass {
    return AVSampleBufferDisplayLayer.self
  }

  var displayLayer: AVSampleBufferDisplayLayer {
    return layer as! AVSampleBufferDisplayLayer
  }

  override init(frame: CGRect) {
    super.init(frame: frame)
    isUserInteractionEnabled = false
    backgroundColor = .clear
    displayLayer.videoGravity = .resizeAspect
  }

  required init?(coder: NSCoder) {
    super.init(coder: coder)
    isUserInteractionEnabled = false
    backgroundColor = .clear
    displayLayer.videoGravity = .resizeAspect
  }
}

@available(iOS 15.0, *)
private final class IosPipControllerImpl: NSObject,
  AVPictureInPictureControllerDelegate,
  AVPictureInPictureSampleBufferPlaybackDelegate
{
  private let channel: FlutterMethodChannel
  private let sourceWindow: () -> UIWindow?
  weak var frameSource: IosPipFrameSource?

  private var pipView: PipSampleBufferView?
  private var pipController: AVPictureInPictureController?
  private var possibleObservation: NSKeyValueObservation?
  private var pendingStartTimeout: DispatchWorkItem?
  private var pendingStartCompletion: ((Bool) -> Void)?
  private var backgroundPauseFallback: DispatchWorkItem?

  private let stateLock = NSLock()
  private var _isArmed: Bool = false
  private var _isActive: Bool = false
  private var _preparingAutomaticStart = false
  private var _displayLayerRef: AVSampleBufferDisplayLayer?

  private var autoEnterRequested = false
  private var isPlaying: Bool = false
  private var positionSeconds: Double = 0.0
  private var durationSeconds: Double = 0.0
  private var playbackRate: Double = 1.0
  private var restoreUserInterfaceTriggered: Bool = false
  private var stoppedProgrammatically: Bool = false

  private let frameQueue = DispatchQueue(
    label: "com.alexmercerind.media_kit_video.pip.frames",
    qos: .userInteractive
  )
  private var hasEnqueuedFrame: Bool = false
  private var lastEnqueuedSize: CGSize = .zero

  var isArmed: Bool {
    stateLock.lock()
    defer { stateLock.unlock() }
    return _isArmed
  }

  var isActive: Bool {
    stateLock.lock()
    defer { stateLock.unlock() }
    return _isActive
  }

  private(set) var isPreparingAutomaticStart: Bool {
    get {
      stateLock.lock()
      defer { stateLock.unlock() }
      return _preparingAutomaticStart
    }
    set {
      stateLock.lock()
      _preparingAutomaticStart = newValue
      stateLock.unlock()
    }
  }

  private func setArmed(_ value: Bool) {
    stateLock.lock()
    _isArmed = value
    stateLock.unlock()
  }

  private func setActive(_ value: Bool) {
    stateLock.lock()
    _isActive = value
    stateLock.unlock()
  }

  private var currentDisplayLayer: AVSampleBufferDisplayLayer? {
    stateLock.lock()
    defer { stateLock.unlock() }
    return _displayLayerRef
  }

  private func setDisplayLayerRef(_ layer: AVSampleBufferDisplayLayer?) {
    stateLock.lock()
    _displayLayerRef = layer
    stateLock.unlock()
  }

  init(channel: FlutterMethodChannel, sourceWindow: @escaping () -> UIWindow?) {
    self.channel = channel
    self.sourceWindow = sourceWindow
    super.init()
    NotificationCenter.default.addObserver(
      self, selector: #selector(sceneWillDeactivate(_:)), name: UIScene.willDeactivateNotification, object: nil
    )
    NotificationCenter.default.addObserver(
      self, selector: #selector(sceneDidActivate(_:)), name: UIScene.didActivateNotification, object: nil
    )
    NotificationCenter.default.addObserver(
      self, selector: #selector(appDidEnterBackground(_:)), name: UIApplication.didEnterBackgroundNotification, object: nil
    )
    NotificationCenter.default.addObserver(
      self, selector: #selector(appWillEnterForeground(_:)), name: UIApplication.willEnterForegroundNotification, object: nil
    )
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(handleDisplayLayerRecoveryNotification),
      name: UIApplication.didBecomeActiveNotification,
      object: nil
    )
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(handleDisplayLayerRecoveryNotification),
      name: .AVSampleBufferDisplayLayerFailedToDecode,
      object: nil
    )
  }

  deinit {
    NotificationCenter.default.removeObserver(self)
    cancelBackgroundPauseFallback()
    cancelPendingStart(result: false)
  }

  private func cancelBackgroundPauseFallback() {
    backgroundPauseFallback?.cancel()
    backgroundPauseFallback = nil
  }

  @objc private func appDidEnterBackground(_ notification: Notification) {
    cancelBackgroundPauseFallback()
    guard autoEnterRequested, isPlaying, !isActive else { return }
    // If iOS does not transition into PiP (e.g. OS auto-PiP disabled or screen locked),
    // pause playback after the handoff deadline instead of leaving invisible audio running.
    let workItem = DispatchWorkItem { [weak self] in
      guard let self = self else { return }
      self.backgroundPauseFallback = nil
      guard !self.isActive,
            UIApplication.shared.applicationState == .background else { return }
      self.isPreparingAutomaticStart = false
      if let window = self.sourceWindow(), let view = self.pipView, view.superview === window {
        window.sendSubviewToBack(view)
      }
      if self.isPlaying {
        self.isPlaying = false
        if let tb = self.pipView?.displayLayer.controlTimebase {
          CMTimebaseSetRate(tb, rate: 0.0)
        }
        self.pipController?.invalidatePlaybackState()
        self.channel.invokeMethod("setPlaying", arguments: ["playing": false])
      }
    }
    backgroundPauseFallback = workItem
    DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: workItem)
  }

  @objc private func appWillEnterForeground(_ notification: Notification) {
    cancelBackgroundPauseFallback()
  }

  @objc private func sceneWillDeactivate(_ notification: Notification) {
    guard autoEnterRequested, isPlaying, !isActive,
          let window = sourceWindow(), (notification.object as? UIWindowScene) === window.windowScene,
          let view = pipView, view.superview === window else { return }
    // Expose the actual inline AVKit surface for the system's Home transition.
    // Flutter owns the foreground video and all interactive controls while the scene is active.
    isPreparingAutomaticStart = true
    window.bringSubviewToFront(view)
    frameSource?.pipRequestFrame()
  }

  @objc private func sceneDidActivate(_ notification: Notification) {
    guard let window = sourceWindow(), (notification.object as? UIWindowScene) === window.windowScene else { return }
    cancelBackgroundPauseFallback()
    isPreparingAutomaticStart = false
    if let view = pipView, view.superview === window {
      window.sendSubviewToBack(view)
    } else if autoEnterRequested {
      _ = setup(autoEnterEnabled: true)
    }
  }

  @objc private func handleDisplayLayerRecoveryNotification() {
    DispatchQueue.main.async { [weak self] in
      guard let self = self, let displayLayer = self.pipView?.displayLayer else { return }
      if displayLayer.status == .failed {
        self.frameQueue.async {
          displayLayer.flush()
          self.hasEnqueuedFrame = false
          DispatchQueue.main.async {
            self.frameSource?.pipRequestFrame()
          }
        }
      }
    }
  }

  func isSupported() -> Bool {
    return AVPictureInPictureController.isPictureInPictureSupported()
  }

  func isAutoEnterSupported() -> Bool {
    return AVPictureInPictureController.isPictureInPictureSupported()
  }

  private func configureAudioSessionForPlayback() {
    let session = AVAudioSession.sharedInstance()
    do {
      if session.category != .playback || session.mode != .moviePlayback {
        try session.setCategory(.playback, mode: .moviePlayback, options: [])
      }
      try session.setActive(true)
    } catch {
      NSLog("[IosPipController] Failed to configure AVAudioSession: \(error)")
    }
  }

  @discardableResult
  private func ensurePipViewAttached() -> PipSampleBufferView? {
    guard let window = sourceWindow() else {
      NSLog("[IosPipController] No active UIWindow found")
      return nil
    }

    let view: PipSampleBufferView
    if let existing = pipView {
      view = existing
    } else {
      view = PipSampleBufferView(frame: window.bounds)
      configureTimebase(for: view.displayLayer)
      pipView = view
      setDisplayLayerRef(view.displayLayer)
    }

    if view.superview !== window {
      view.removeFromSuperview()
      if let rootView = window.rootViewController?.view, rootView.superview === window {
        window.insertSubview(view, belowSubview: rootView)
      } else {
        window.insertSubview(view, at: 0)
      }
      view.frame = window.bounds
      view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    }

    return view
  }

  private func configureTimebase(for displayLayer: AVSampleBufferDisplayLayer) {
    if displayLayer.controlTimebase == nil {
      var timebase: CMTimebase?
      let status = CMTimebaseCreateWithSourceClock(
        allocator: kCFAllocatorDefault,
        sourceClock: CMClockGetHostTimeClock(),
        timebaseOut: &timebase
      )
      if status == noErr, let tb = timebase {
        CMTimebaseSetTime(tb, time: CMTime(seconds: max(0.0, positionSeconds), preferredTimescale: 600))
        CMTimebaseSetRate(tb, rate: isPlaying ? playbackRate : 0.0)
        displayLayer.controlTimebase = tb
      }
    }
  }

  func setup(autoEnterEnabled: Bool) -> Bool {
    autoEnterRequested = autoEnterEnabled
    guard isSupported() else {
      return false
    }

    configureAudioSessionForPlayback()

    guard let view = ensurePipViewAttached() else {
      return false
    }

    if pipController == nil {
      let contentSource = AVPictureInPictureController.ContentSource(
        sampleBufferDisplayLayer: view.displayLayer,
        playbackDelegate: self
      )
      let controller = AVPictureInPictureController(contentSource: contentSource)
      controller.delegate = self
      pipController = controller
    }

    pipController?.canStartPictureInPictureAutomaticallyFromInline = autoEnterEnabled && isPlaying
    setArmed(true)

    frameSource?.pipRequestFrame()

    pipController?.invalidatePlaybackState()
    return true
  }

  func disableAutoEnter() {
    autoEnterRequested = false
    isPreparingAutomaticStart = false
    cancelBackgroundPauseFallback()
    setArmed(false)
    pipController?.canStartPictureInPictureAutomaticallyFromInline = false
    if !isActive {
      teardownControllerAndView()
    }
  }

  func start(completion: @escaping (Bool) -> Void) {
    guard isSupported() else {
      completion(false)
      return
    }

    configureAudioSessionForPlayback()

    if pipController == nil {
      guard setup(autoEnterEnabled: autoEnterRequested) else {
        completion(false)
        return
      }
    } else {
      _ = ensurePipViewAttached()
    }

    guard let controller = pipController else {
      completion(false)
      return
    }

    frameSource?.pipRequestFrame()

    if controller.isPictureInPictureActive {
      completion(true)
      return
    }

    guard pendingStartCompletion == nil else {
      completion(false)
      return
    }
    pendingStartCompletion = completion
    possibleObservation = controller.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] ctrl, _ in
      DispatchQueue.main.async {
        guard let self = self, self.pipController === ctrl, self.possibleObservation != nil,
              ctrl.isPictureInPicturePossible else { return }
        self.possibleObservation?.invalidate()
        self.possibleObservation = nil
        if !self.isActive {
          ctrl.startPictureInPicture()
        }
      }
    }

    let timeout = DispatchWorkItem { [weak self] in
      self?.cancelPendingStart(result: false)
    }
    pendingStartTimeout = timeout
    DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: timeout)
  }

  private func cancelPendingStart(result: Bool) {
    possibleObservation?.invalidate()
    possibleObservation = nil
    pendingStartTimeout?.cancel()
    pendingStartTimeout = nil
    let completion = pendingStartCompletion
    pendingStartCompletion = nil
    completion?(result)
  }

  func stop() {
    cancelPendingStart(result: false)
    if let controller = pipController, controller.isPictureInPictureActive {
      stoppedProgrammatically = true
      controller.stopPictureInPicture()
    } else if !isArmed {
      teardownControllerAndView()
    }
  }

  func updatePlaybackState(
    playing: Bool,
    positionSeconds: Double,
    durationSeconds: Double,
    rate: Double
  ) {
    let stateChanged =
      (self.isPlaying != playing)
      || (abs(self.durationSeconds - durationSeconds) >= 0.5)
      || (abs(self.playbackRate - rate) >= 0.01)

    let startedPlaying = playing && !self.isPlaying
    self.isPlaying = playing
    self.positionSeconds = max(0.0, positionSeconds)
    self.durationSeconds = max(0.0, durationSeconds)
    self.playbackRate = rate > 0 ? rate : 1.0

    if startedPlaying && autoEnterRequested && pipController == nil {
      _ = setup(autoEnterEnabled: true)
    }
    if stateChanged {
      pipController?.canStartPictureInPictureAutomaticallyFromInline = autoEnterRequested && playing
    }

    var jumped = false
    if let displayLayer = pipView?.displayLayer {
      configureTimebase(for: displayLayer)
      if let tb = displayLayer.controlTimebase {
        let currentTbTime = CMTimeGetSeconds(CMTimebaseGetTime(tb))
        let drift = abs(currentTbTime - self.positionSeconds)
        jumped = !currentTbTime.isFinite || drift > 0.35
        if stateChanged || jumped {
          CMTimebaseSetTime(tb, time: CMTime(seconds: self.positionSeconds, preferredTimescale: 600))
        }
        if stateChanged { CMTimebaseSetRate(tb, rate: playing ? self.playbackRate : 0.0) }
      }
      if jumped && isActive {
        frameQueue.async {
          displayLayer.flush()
        }
      }
    }

    if stateChanged || jumped {
      pipController?.invalidatePlaybackState()
    }
  }

  func dispose() {
    autoEnterRequested = false
    isPreparingAutomaticStart = false
    cancelBackgroundPauseFallback()
    setArmed(false)
    cancelPendingStart(result: false)
    if let controller = pipController, controller.isPictureInPictureActive {
      controller.contentSource = nil
    }
    teardownControllerAndView()
    if isActive {
      setActive(false)
      frameSource?.pipDidStop()
      notifyStateChanged("stopped", error: nil)
    }
  }

  private func teardownControllerAndView() {
    cancelPendingStart(result: false)
    pipController?.delegate = nil
    pipController?.canStartPictureInPictureAutomaticallyFromInline = false
    pipController = nil

    let viewToRemove = pipView
    pipView = nil
    setDisplayLayerRef(nil)

    frameQueue.sync {
      self.hasEnqueuedFrame = false
      self.lastEnqueuedSize = .zero
    }

    viewToRemove?.displayLayer.flushAndRemoveImage()
    viewToRemove?.removeFromSuperview()
  }

  // MARK: - Frame Enqueueing

  func enqueuePixelBuffer(_ srcBuffer: CVPixelBuffer) {
    let width = CVPixelBufferGetWidth(srcBuffer)
    let height = CVPixelBufferGetHeight(srcBuffer)
    guard width > 0, height > 0 else { return }

    guard let displayLayer = currentDisplayLayer else { return }

    // The render pool keeps this surface immutable until the display layer releases the sample.
    frameQueue.sync {
      self.enqueueSample(srcBuffer, width: width, height: height, to: displayLayer)
    }
  }

  private func enqueueSample(
    _ pixelBuffer: CVPixelBuffer,
    width: Int,
    height: Int,
    to displayLayer: AVSampleBufferDisplayLayer
  ) {
    var formatDescription: CMVideoFormatDescription?
    let fmtStatus = CMVideoFormatDescriptionCreateForImageBuffer(
      allocator: kCFAllocatorDefault,
      imageBuffer: pixelBuffer,
      formatDescriptionOut: &formatDescription
    )
    guard fmtStatus == noErr, let formatDesc = formatDescription else {
      return
    }

    let pts = CMTimebaseGetTime(displayLayer.timebase)
    var timingInfo = CMSampleTimingInfo(
      duration: .invalid,
      presentationTimeStamp: pts.isValid ? pts : .zero,
      decodeTimeStamp: .invalid
    )

    var sampleBuffer: CMSampleBuffer?
    let sbStatus = CMSampleBufferCreateReadyWithImageBuffer(
      allocator: kCFAllocatorDefault,
      imageBuffer: pixelBuffer,
      formatDescription: formatDesc,
      sampleTiming: &timingInfo,
      sampleBufferOut: &sampleBuffer
    )
    guard sbStatus == noErr, let sb = sampleBuffer else {
      return
    }

    if let attachments = CMSampleBufferGetSampleAttachmentsArray(sb, createIfNecessary: true),
       CFArrayGetCount(attachments) > 0
    {
      let dict = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
      CFDictionarySetValue(
        dict,
        Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
        Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()
      )
    }

    let newSize = CGSize(width: width, height: height)
    if displayLayer.status == .failed {
      displayLayer.flush()
    } else if hasEnqueuedFrame && lastEnqueuedSize != newSize {
      displayLayer.flush()
    }

    if displayLayer.isReadyForMoreMediaData {
      displayLayer.enqueue(sb)
      hasEnqueuedFrame = true
      lastEnqueuedSize = newSize
    }
  }

  // MARK: - Channel Notifications

  private func notifyStateChanged(_ state: String, error: String?) {
    DispatchQueue.main.async { [weak self] in
      var args: [String: Any] = ["state": state]
      if let error = error {
        args["error"] = error
      }
      self?.channel.invokeMethod("stateChanged", arguments: args)
    }
  }

  // MARK: - AVPictureInPictureControllerDelegate

  func pictureInPictureControllerWillStartPictureInPicture(
    _ pictureInPictureController: AVPictureInPictureController
  ) {
    cancelBackgroundPauseFallback()
    setActive(true)
    isPreparingAutomaticStart = false
    restoreUserInterfaceTriggered = false
    stoppedProgrammatically = false
    configureAudioSessionForPlayback()
    frameSource?.pipWillStart()
  }

  func pictureInPictureControllerDidStartPictureInPicture(
    _ pictureInPictureController: AVPictureInPictureController
  ) {
    cancelBackgroundPauseFallback()
    setActive(true)
    if let window = sourceWindow(), let view = pipView, view.superview === window {
      window.sendSubviewToBack(view)
    }
    pipController?.invalidatePlaybackState()
    cancelPendingStart(result: true)
    notifyStateChanged("started", error: nil)
  }

  func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    failedToStartPictureInPictureWithError error: Error
  ) {
    cancelBackgroundPauseFallback()
    isPreparingAutomaticStart = false
    if let window = sourceWindow(), let view = pipView, view.superview === window {
      window.sendSubviewToBack(view)
    }
    NSLog("[IosPipController] Failed to start PiP: \(error)")
    setActive(false)
    frameSource?.pipDidStop()
    cancelPendingStart(result: false)
    notifyStateChanged("failed", error: error.localizedDescription)
  }

  func pictureInPictureControllerWillStopPictureInPicture(
    _ pictureInPictureController: AVPictureInPictureController
  ) {
    // Keep feeding frames until DidStop so the closing animation stays smooth.
  }

  func pictureInPictureControllerDidStopPictureInPicture(
    _ pictureInPictureController: AVPictureInPictureController
  ) {
    let closedInBackground =
      !restoreUserInterfaceTriggered
      && !stoppedProgrammatically
      && UIApplication.shared.applicationState != .active
    setActive(false)
    restoreUserInterfaceTriggered = false
    stoppedProgrammatically = false
    frameSource?.pipDidStop()
    notifyStateChanged("stopped", error: nil)

    if closedInBackground {
      DispatchQueue.main.async { [weak self] in
        self?.channel.invokeMethod("closedByUser", arguments: nil)
      }
    }

    if !isArmed {
      teardownControllerAndView()
    }
  }

  func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
  ) {
    restoreUserInterfaceTriggered = true
    completionHandler(true)
  }

  // MARK: - AVPictureInPictureSampleBufferPlaybackDelegate

  func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    setPlaying playing: Bool
  ) {
    isPlaying = playing
    pictureInPictureController.canStartPictureInPictureAutomaticallyFromInline = autoEnterRequested && playing
    if let tb = pipView?.displayLayer.controlTimebase {
      CMTimebaseSetRate(tb, rate: playing ? playbackRate : 0.0)
    }
    pictureInPictureController.invalidatePlaybackState()
    DispatchQueue.main.async { [weak self] in
      self?.channel.invokeMethod("setPlaying", arguments: ["playing": playing])
    }
  }

  func pictureInPictureControllerTimeRangeForPlayback(
    _ pictureInPictureController: AVPictureInPictureController
  ) -> CMTimeRange {
    if durationSeconds > 0 && durationSeconds.isFinite {
      return CMTimeRange(
        start: .zero,
        duration: CMTime(seconds: durationSeconds, preferredTimescale: 600)
      )
    }
    return CMTimeRange(start: .zero, duration: .positiveInfinity)
  }

  func pictureInPictureControllerIsPlaybackPaused(
    _ pictureInPictureController: AVPictureInPictureController
  ) -> Bool {
    return !isPlaying
  }

  func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    didTransitionToRenderSize newRenderSize: CMVideoDimensions
  ) {
    guard newRenderSize.width > 0, newRenderSize.height > 0 else { return }
    frameSource?.pipDidChangeRenderSize(
      CGSize(width: Int(newRenderSize.width), height: Int(newRenderSize.height))
    )
  }

  func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    skipByInterval skipInterval: CMTime,
    completion completionHandler: @escaping () -> Void
  ) {
    let deltaSeconds = CMTimeGetSeconds(skipInterval)
    if deltaSeconds.isFinite {
      var target = positionSeconds + deltaSeconds
      if durationSeconds > 0 && durationSeconds.isFinite {
        target = min(max(0.0, target), durationSeconds)
      } else {
        target = max(0.0, target)
      }
      positionSeconds = target
      if let displayLayer = pipView?.displayLayer {
        if let tb = displayLayer.controlTimebase {
          CMTimebaseSetTime(tb, time: CMTime(seconds: target, preferredTimescale: 600))
        }
        frameQueue.async {
          displayLayer.flush()
        }
      }
      pictureInPictureController.invalidatePlaybackState()
      DispatchQueue.main.async { [weak self] in
        self?.channel.invokeMethod("skipByInterval", arguments: ["seconds": deltaSeconds])
      }
    }
    completionHandler()
  }
}
