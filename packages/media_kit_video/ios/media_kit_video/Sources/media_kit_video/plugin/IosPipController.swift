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
  func pipRequestCurrentPixelBuffer() -> CVPixelBuffer?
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

  public var isActive: Bool {
    if #available(iOS 15.0, *) {
      return (impl as? IosPipControllerImpl)?.isActive ?? false
    }
    return false
  }

  public init(binaryMessenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: IosPipManager.CHANNEL_NAME,
      binaryMessenger: binaryMessenger
    )
    super.init()

    if #available(iOS 15.0, *) {
      impl = IosPipControllerImpl(channel: channel)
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
      let aspectWidth = (args?["aspectWidth"] as? NSNumber)?.doubleValue ?? 16.0
      let aspectHeight = (args?["aspectHeight"] as? NSNumber)?.doubleValue ?? 9.0
      let autoEnterEnabled = (args?["autoEnterEnabled"] as? NSNumber)?.boolValue ?? false
      DispatchQueue.main.async {
        let ok = controller.setup(
          aspectWidth: aspectWidth,
          aspectHeight: aspectHeight,
          autoEnterEnabled: autoEnterEnabled
        )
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
  weak var frameSource: IosPipFrameSource?

  private var pipView: PipSampleBufferView?
  private var pipController: AVPictureInPictureController?
  private var possibleObservation: NSKeyValueObservation?
  private var pendingStartTimeout: DispatchWorkItem?
  private var pendingStartCompletion: ((Bool) -> Void)?

  private let stateLock = NSLock()
  private var _isArmed: Bool = false
  private var _isActive: Bool = false
  private var _displayLayerRef: AVSampleBufferDisplayLayer?

  private var isPlaying: Bool = true
  private var positionSeconds: Double = 0.0
  private var durationSeconds: Double = 0.0
  private var playbackRate: Double = 1.0
  private var lastAspectWidth: Double = 16.0
  private var lastAspectHeight: Double = 9.0
  private var restoreUserInterfaceTriggered: Bool = false
  private var stoppedProgrammatically: Bool = false

  private let frameQueue = DispatchQueue(
    label: "com.alexmercerind.media_kit_video.pip.frames",
    qos: .userInteractive
  )
  private var pixelBufferPool: CVPixelBufferPool?
  private var poolWidth: Int = 0
  private var poolHeight: Int = 0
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

  init(channel: FlutterMethodChannel) {
    self.channel = channel
    super.init()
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
    cancelPendingStart(result: false)
  }

  @objc private func handleDisplayLayerRecoveryNotification() {
    DispatchQueue.main.async { [weak self] in
      guard let self = self, let displayLayer = self.pipView?.displayLayer else { return }
      if displayLayer.status == .failed {
        let source = self.frameSource
        self.frameQueue.async { [weak self] in
          guard let self = self else { return }
          displayLayer.flush()
          self.hasEnqueuedFrame = false
          if let buf = source?.pipRequestCurrentPixelBuffer() {
            let width = CVPixelBufferGetWidth(buf)
            let height = CVPixelBufferGetHeight(buf)
            if width > 0, height > 0, let dst = self.copyToPooledPixelBuffer(buf, width: width, height: height) {
              self.enqueueCopiedPixelBuffer(dst, width: width, height: height, to: displayLayer)
            }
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

  private static func activeKeyWindow() -> UIWindow? {
    let scenes = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
    if let foreground = scenes.first(where: { $0.activationState == .foregroundActive }) {
      return foreground.windows.first(where: { $0.isKeyWindow }) ?? foreground.windows.first
    }
    if let foregroundInactive = scenes.first(where: { $0.activationState == .foregroundInactive }) {
      return foregroundInactive.windows.first(where: { $0.isKeyWindow }) ?? foregroundInactive.windows.first
    }
    return scenes.first?.windows.first(where: { $0.isKeyWindow }) ?? scenes.first?.windows.first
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
    guard let window = IosPipControllerImpl.activeKeyWindow() else {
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

  func setup(aspectWidth: Double, aspectHeight: Double, autoEnterEnabled: Bool) -> Bool {
    guard isSupported() else {
      return false
    }

    if aspectWidth > 0 && aspectHeight > 0 {
      lastAspectWidth = aspectWidth
      lastAspectHeight = aspectHeight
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

    pipController?.canStartPictureInPictureAutomaticallyFromInline = autoEnterEnabled
    setArmed(true)

    if let currentBuffer = frameSource?.pipRequestCurrentPixelBuffer() {
      enqueuePixelBuffer(currentBuffer)
    } else if !hasEnqueuedFrame {
      enqueuePlaceholderFrame(aspectWidth: lastAspectWidth, aspectHeight: lastAspectHeight)
    }

    pipController?.invalidatePlaybackState()
    return true
  }

  func disableAutoEnter() {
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
      guard setup(aspectWidth: lastAspectWidth, aspectHeight: lastAspectHeight, autoEnterEnabled: false) else {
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

    if let currentBuffer = frameSource?.pipRequestCurrentPixelBuffer() {
      enqueuePixelBuffer(currentBuffer)
    } else if !hasEnqueuedFrame {
      enqueuePlaceholderFrame(aspectWidth: lastAspectWidth, aspectHeight: lastAspectHeight)
    }

    if controller.isPictureInPictureActive {
      completion(true)
      return
    }

    if controller.isPictureInPicturePossible {
      controller.startPictureInPicture()
      completion(true)
      return
    }

    cancelPendingStart(result: false)
    pendingStartCompletion = completion

    possibleObservation = controller.observe(\.isPictureInPicturePossible, options: [.new]) { [weak self] ctrl, _ in
      DispatchQueue.main.async {
        guard let self = self else { return }
        if ctrl.isPictureInPicturePossible {
          self.cancelPendingStart(result: nil)
          ctrl.startPictureInPicture()
          let cb = self.pendingStartCompletion
          self.pendingStartCompletion = nil
          cb?(true)
        }
      }
    }

    let timeoutWork = DispatchWorkItem { [weak self] in
      guard let self = self else { return }
      self.possibleObservation?.invalidate()
      self.possibleObservation = nil
      self.pendingStartTimeout = nil
      let cb = self.pendingStartCompletion
      self.pendingStartCompletion = nil
      if let ctrl = self.pipController, ctrl.isPictureInPicturePossible {
        ctrl.startPictureInPicture()
        cb?(true)
      } else {
        cb?(false)
      }
    }
    pendingStartTimeout = timeoutWork
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: timeoutWork)
  }

  private func cancelPendingStart(result: Bool?) {
    possibleObservation?.invalidate()
    possibleObservation = nil
    pendingStartTimeout?.cancel()
    pendingStartTimeout = nil
    if let res = result, let cb = pendingStartCompletion {
      pendingStartCompletion = nil
      cb(res)
    }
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

    self.isPlaying = playing
    self.positionSeconds = max(0.0, positionSeconds)
    self.durationSeconds = max(0.0, durationSeconds)
    self.playbackRate = rate > 0 ? rate : 1.0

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
        CMTimebaseSetRate(tb, rate: playing ? self.playbackRate : 0.0)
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
    pipController?.delegate = nil
    pipController?.canStartPictureInPictureAutomaticallyFromInline = false
    pipController = nil

    let viewToRemove = pipView
    pipView = nil
    setDisplayLayerRef(nil)

    frameQueue.sync {
      self.pixelBufferPool = nil
      self.poolWidth = 0
      self.poolHeight = 0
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

    frameQueue.sync {
      guard let dstBuffer = self.copyToPooledPixelBuffer(srcBuffer, width: width, height: height) else {
        return
      }
      self.enqueueCopiedPixelBuffer(dstBuffer, width: width, height: height, to: displayLayer)
    }
  }

  private func enqueuePlaceholderFrame(aspectWidth: Double, aspectHeight: Double) {
    guard let displayLayer = pipView?.displayLayer else { return }
    let ratio = (aspectWidth > 0 && aspectHeight > 0) ? (aspectWidth / aspectHeight) : (16.0 / 9.0)
    let targetWidth = 480
    let targetHeight = max(2, Int((Double(targetWidth) / ratio).rounded()) & ~1)

    frameQueue.sync {
      guard let dstBuffer = self.allocatePooledPixelBuffer(width: targetWidth, height: targetHeight) else {
        return
      }
      CVPixelBufferLockBaseAddress(dstBuffer, [])
      if let base = CVPixelBufferGetBaseAddress(dstBuffer) {
        let bytesPerRow = CVPixelBufferGetBytesPerRow(dstBuffer)
        let totalPixels = (bytesPerRow / 4) * targetHeight
        let ptr = base.assumingMemoryBound(to: UInt32.self)
        // Opaque black in 32BGRA (little-endian: B=0, G=0, R=0, A=255 -> 0xFF000000)
        for i in 0..<totalPixels {
          ptr[i] = 0xFF000000
        }
      }
      CVPixelBufferUnlockBaseAddress(dstBuffer, [])
      self.enqueueCopiedPixelBuffer(dstBuffer, width: targetWidth, height: targetHeight, to: displayLayer)
    }
  }

  private func ensurePool(width: Int, height: Int) -> CVPixelBufferPool? {
    if let pool = pixelBufferPool, poolWidth == width, poolHeight == height {
      return pool
    }
    pixelBufferPool = nil
    poolWidth = width
    poolHeight = height

    let poolAttrs: [CFString: Any] = [
      kCVPixelBufferPoolMinimumBufferCountKey: 4
    ]
    let bufferAttrs: [CFString: Any] = [
      kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
      kCVPixelBufferWidthKey: width,
      kCVPixelBufferHeightKey: height,
      kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary,
      kCVPixelBufferMetalCompatibilityKey: true,
    ]
    var newPool: CVPixelBufferPool?
    let status = CVPixelBufferPoolCreate(
      kCFAllocatorDefault,
      poolAttrs as CFDictionary,
      bufferAttrs as CFDictionary,
      &newPool
    )
    if status == kCVReturnSuccess {
      pixelBufferPool = newPool
    }
    return pixelBufferPool
  }

  private func allocatePooledPixelBuffer(width: Int, height: Int) -> CVPixelBuffer? {
    guard let pool = ensurePool(width: width, height: height) else { return nil }
    var pixelBuffer: CVPixelBuffer?
    let status = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixelBuffer)
    guard status == kCVReturnSuccess, let dst = pixelBuffer else { return nil }

    CVBufferSetAttachment(
      dst,
      kCVImageBufferColorPrimariesKey,
      kCVImageBufferColorPrimaries_ITU_R_709_2,
      .shouldPropagate
    )
    CVBufferSetAttachment(
      dst,
      kCVImageBufferTransferFunctionKey,
      kCVImageBufferTransferFunction_ITU_R_709_2,
      .shouldPropagate
    )
    return dst
  }

  private func copyToPooledPixelBuffer(_ src: CVPixelBuffer, width: Int, height: Int) -> CVPixelBuffer? {
    guard let dst = allocatePooledPixelBuffer(width: width, height: height) else {
      return nil
    }

    CVPixelBufferLockBaseAddress(src, .readOnly)
    CVPixelBufferLockBaseAddress(dst, [])
    defer {
      CVPixelBufferUnlockBaseAddress(dst, [])
      CVPixelBufferUnlockBaseAddress(src, .readOnly)
    }

    guard let srcBase = CVPixelBufferGetBaseAddress(src),
          let dstBase = CVPixelBufferGetBaseAddress(dst)
    else {
      return nil
    }

    let srcBytesPerRow = CVPixelBufferGetBytesPerRow(src)
    let dstBytesPerRow = CVPixelBufferGetBytesPerRow(dst)

    if srcBytesPerRow == dstBytesPerRow {
      memcpy(dstBase, srcBase, height * srcBytesPerRow)
    } else {
      let rowBytes = min(srcBytesPerRow, dstBytesPerRow)
      for y in 0..<height {
        memcpy(dstBase.advanced(by: y * dstBytesPerRow), srcBase.advanced(by: y * srcBytesPerRow), rowBytes)
      }
    }

    return dst
  }

  private func enqueueCopiedPixelBuffer(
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
    setActive(true)
    restoreUserInterfaceTriggered = false
    stoppedProgrammatically = false
    configureAudioSessionForPlayback()
    frameSource?.pipWillStart()
  }

  func pictureInPictureControllerDidStartPictureInPicture(
    _ pictureInPictureController: AVPictureInPictureController
  ) {
    setActive(true)
    pipController?.invalidatePlaybackState()
    notifyStateChanged("started", error: nil)
  }

  func pictureInPictureController(
    _ pictureInPictureController: AVPictureInPictureController,
    failedToStartPictureInPictureWithError error: Error
  ) {
    NSLog("[IosPipController] Failed to start PiP: \(error)")
    setActive(false)
    frameSource?.pipDidStop()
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
