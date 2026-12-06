import CoreGraphics
import Foundation

#if os(iOS)
  import CoreVideo
  import UIKit
#endif

#if SWIFT_PACKAGE
  import Mpv
#endif

#if canImport(Flutter)
  import Flutter
#elseif canImport(FlutterMacOS)
  import FlutterMacOS
#endif

// This class creates and manipulates the different types of FlutterTexture,
// handles resizing, rendering calls, and notify Flutter when a new frame is
// available to render.
//
// To improve the user experience, a worker is used to execute heavy tasks on a
// dedicated thread.
public class VideoOutput: NSObject {
  // Will be called on the main thread
  public typealias TextureUpdateCallback = (Int64, CGSize) -> Void

  private static let isSimulator: Bool = {
    let isSim: Bool
    #if targetEnvironment(simulator)
      isSim = true
    #else
      isSim = false
    #endif
    return isSim
  }()

  private let handle: OpaquePointer
  private let enableHardwareAcceleration: Bool
  private let registry: FlutterTextureRegistry
  private let textureUpdateCallback: TextureUpdateCallback
  private let worker: Worker = .init()
  private var width: Int64?
  private var height: Int64?
  private var texture: SafeResizableTexture?
  private var textureId: Int64 = -1
  private var currentSize: CGSize = CGSize.zero
  private var disposed: Bool = false

  #if os(iOS)
    private weak var pipManager: IosPipManager?
    private var isPipActive: Bool = false
    private var isAppBackgrounded: Bool = false
    private var isBackgroundSuspended: Bool = false
    private var usingSoftwareFallback: Bool = false
    private var lastPipPreviewPushTime: CFAbsoluteTime = 0
    private var lastPipPreviewSize: CGSize = .zero
    private var pipPreferredRenderSize: CGSize = .zero
  #endif

  #if os(iOS)
    init(
      handle: Int64,
      configuration: VideoOutputConfiguration,
      registry: FlutterTextureRegistry,
      pipManager: IosPipManager?,
      textureUpdateCallback: @escaping TextureUpdateCallback
    ) {
      let handle = OpaquePointer(bitPattern: Int(handle))
      assert(handle != nil, "handle casting")

      self.handle = handle!
      width = configuration.width
      height = configuration.height
      enableHardwareAcceleration = configuration.enableHardwareAcceleration
      self.registry = registry
      self.pipManager = pipManager
      self.textureUpdateCallback = textureUpdateCallback

      super.init()

      NotificationCenter.default.addObserver(
        self,
        selector: #selector(handleDidEnterBackground),
        name: UIApplication.didEnterBackgroundNotification,
        object: nil
      )
      NotificationCenter.default.addObserver(
        self,
        selector: #selector(handleDidBecomeActive),
        name: UIApplication.didBecomeActiveNotification,
        object: nil
      )

      worker.enqueue {
        self._init()
      }
    }
  #else
    init(
      handle: Int64,
      configuration: VideoOutputConfiguration,
      registry: FlutterTextureRegistry,
      textureUpdateCallback: @escaping TextureUpdateCallback
    ) {
      let handle = OpaquePointer(bitPattern: Int(handle))
      assert(handle != nil, "handle casting")

      self.handle = handle!
      width = configuration.width
      height = configuration.height
      enableHardwareAcceleration = configuration.enableHardwareAcceleration
      self.registry = registry
      self.textureUpdateCallback = textureUpdateCallback

      super.init()

      worker.enqueue {
        self._init()
      }
    }
  #endif

  deinit {
    #if os(iOS)
      NotificationCenter.default.removeObserver(self)
    #endif
    disposed = true
    let tex = texture
    texture = nil
    worker.enqueueSync {
      tex?.clearChild()
    }
    worker.cancel()
    disposeTextureId()
  }

  public func setSize(width: Int64?, height: Int64?) {
    worker.enqueue {
      self.width = width
      self.height = height
    }
  }

  private func _init() {
    let useHardwareAcceleration =
      VideoOutput.isSimulator ? false : enableHardwareAcceleration

    NSLog(
      "VideoOutput: enableHardwareAcceleration: \(useHardwareAcceleration)"
    )

    if VideoOutput.isSimulator {
      NSLog(
        "VideoOutput: warning: hardware rendering is disabled in the iOS simulator, due to an incompatibility with OpenGL ES"
      )
    }

    if useHardwareAcceleration {
      texture = SafeResizableTexture(
        TextureHW(
          handle: handle,
          // Use `weak self` to prevent memory leaks
          updateCallback: { [weak self]() in
            guard let that = self else {
              return
            }
            that.updateCallback()
          }
        )
      )
    } else {
      #if os(iOS)
        usingSoftwareFallback = true
      #endif
      texture = SafeResizableTexture(
        TextureSW(
          handle: handle,
          // Use `weak self` to prevent memory leaks
          updateCallback: { [weak self]() in
            guard let that = self else {
              return
            }
            that.updateCallback()
          }
        )
      )
    }

    DispatchQueue.main.async { [weak self]() in
      guard let that = self, !that.disposed else {
        return
      }
      that.registerTextureId()
    }
  }

  // Must be run on the main thread
  private func registerTextureId() {
    guard let tex = texture else { return }
    // Textures must be registered on the platform thread.
    textureId = registry.register(tex)
    // textureUpdateCallback must run on the main thread
    textureUpdateCallback(textureId, CGSize(width: 0, height: 0))
  }

  private func disposeTextureId() {
    let registry_ = self.registry
    let textureId_ = self.textureId
    textureId = -1
    if textureId_ >= 0 {
      DispatchQueue.main.async {
        // Textures must be unregistered on the platform thread
        registry_.unregisterTexture(textureId_)
      }
    }
  }

  public func updateCallback() {
    worker.enqueue {
      self._updateCallback()
    }
  }

  #if os(iOS)
    public func pipWillStart() {
      worker.enqueueSync {
        self.isPipActive = true
        self.isBackgroundSuspended = false
        self.switchToSoftwareIfNeeded()
        self._updateCallback()
      }
    }

    public func pipDidStop() {
      worker.enqueue {
        self.isPipActive = false
        if self.isAppBackgrounded {
          self.isBackgroundSuspended = true
        } else {
          self.switchToHardwareIfNeeded()
          self._updateCallback()
        }
      }
    }

    public func pipDidChangeRenderSize(_ size: CGSize) {
      worker.enqueue {
        self.pipPreferredRenderSize = size
      }
    }

    public func requestCurrentPixelBuffer() -> CVPixelBuffer? {
      guard !disposed, let tex = texture else { return nil }
      return tex.copyPixelBuffer()?.takeRetainedValue()
    }

    @objc private func handleDidEnterBackground() {
      worker.enqueueSync {
        self.isAppBackgrounded = true
        if self.isPipActive || (self.pipManager?.isArmed == true) {
          self.switchToSoftwareIfNeeded()
        }
        if !self.isPipActive {
          self.isBackgroundSuspended = true
          if let hw = self.texture?.currentChild as? TextureHW {
            hw.finishGL()
          }
        }
      }
    }

    @objc private func handleDidBecomeActive() {
      worker.enqueue {
        self.isAppBackgrounded = false
        self.isBackgroundSuspended = false
        if !self.isPipActive {
          self.switchToHardwareIfNeeded()
        }
        self._updateCallback()
      }
    }

    // Must run on `worker` thread.
    // Frees TextureHW's mpv_render_context completely BEFORE creating TextureSW,
    // because libmpv allows only a single render context per mpv_handle.
    private func switchToSoftwareIfNeeded() {
      guard !disposed, let safeTexture = texture else { return }
      if usingSoftwareFallback { return }

      var hadHW = false
      if let hw = safeTexture.currentChild as? TextureHW {
        hw.finishGL()
        hadHW = true
      }

      if !hadHW {
        usingSoftwareFallback = true
        return
      }

      NSLog("VideoOutput: switching to TextureSW for iOS PiP")
      safeTexture.clearChild()
      mpv_set_property_string(handle, "hwdec", "auto-copy")

      let sw = TextureSW(
        handle: handle,
        updateCallback: { [weak self]() in
          guard let that = self else { return }
          that.updateCallback()
        }
      )
      safeTexture.replaceChild(sw)
      usingSoftwareFallback = true
      currentSize = .zero
    }

    // Must run on `worker` thread.
    private func switchToHardwareIfNeeded() {
      guard !disposed, !isAppBackgrounded, let safeTexture = texture else { return }
      guard enableHardwareAcceleration && !VideoOutput.isSimulator else { return }
      guard usingSoftwareFallback else { return }

      NSLog("VideoOutput: restoring TextureHW after iOS PiP")
      safeTexture.clearChild()
      mpv_set_property_string(handle, "hwdec", "auto")

      let hw = TextureHW(
        handle: handle,
        updateCallback: { [weak self]() in
          guard let that = self else { return }
          that.updateCallback()
        }
      )
      safeTexture.replaceChild(hw)
      usingSoftwareFallback = false
      currentSize = .zero
    }

    private func computePipRenderSize(for sourceSize: CGSize) -> CGSize {
      let maxDim: CGFloat = 960.0
      let targetMax: CGFloat
      if pipPreferredRenderSize.width > 0 && pipPreferredRenderSize.height > 0 {
        let requested = max(pipPreferredRenderSize.width, pipPreferredRenderSize.height)
        targetMax = min(maxDim, max(480.0, requested))
      } else {
        targetMax = maxDim
      }
      let longest = max(sourceSize.width, sourceSize.height)
      if longest <= targetMax {
        let w = max(2, Int(sourceSize.width.rounded()) & ~1)
        let h = max(2, Int(sourceSize.height.rounded()) & ~1)
        return CGSize(width: w, height: h)
      }
      let scale = targetMax / longest
      let w = max(2, Int((sourceSize.width * scale).rounded()) & ~1)
      let h = max(2, Int((sourceSize.height * scale).rounded()) & ~1)
      return CGSize(width: w, height: h)
    }
  #endif

  private func _updateCallback() {
    if disposed {
      return
    }

    #if os(iOS)
      if isBackgroundSuspended || (isAppBackgrounded && !isPipActive) {
        return
      }
    #endif

    guard let tex = texture else {
      return
    }

    let sourceSize = videoSize
    if sourceSize.width == 0 || sourceSize.height == 0 {
      return
    }

    #if os(iOS)
      let renderSize = isPipActive ? computePipRenderSize(for: sourceSize) : sourceSize
    #else
      let renderSize = sourceSize
    #endif

    if currentSize != renderSize {
      currentSize = renderSize

      tex.resize(renderSize)
      #if os(iOS)
        let notifyFlutter = !isAppBackgrounded
      #else
        let notifyFlutter = true
      #endif
      if notifyFlutter {
        DispatchQueue.main.async { [weak self] in
          guard let that = self, !that.disposed, that.textureId >= 0 else { return }
          // textureUpdateCallback must run on the main thread
          that.textureUpdateCallback(that.textureId, sourceSize)
        }
      }
    }

    if disposed {
      return
    }

    tex.render(renderSize)

    #if os(iOS)
      if let pip = pipManager {
        if isPipActive {
          if let pixelBuffer = tex.copyPixelBuffer()?.takeRetainedValue() {
            pip.enqueuePixelBuffer(pixelBuffer)
          }
        } else if pip.isArmed {
          let now = CFAbsoluteTimeGetCurrent()
          if lastPipPreviewSize != renderSize || (now - lastPipPreviewPushTime) >= 0.5 {
            if let pixelBuffer = tex.copyPixelBuffer()?.takeRetainedValue() {
              pip.enqueuePixelBuffer(pixelBuffer)
              lastPipPreviewPushTime = now
              lastPipPreviewSize = renderSize
            }
          }
        }
      }

      if !isAppBackgrounded {
        DispatchQueue.main.async { [weak self] in
          guard let that = self, !that.disposed, that.textureId >= 0 else { return }
          // Textures must be marked as available from the main thread
          that.registry.textureFrameAvailable(that.textureId)
        }
      }
    #else
      DispatchQueue.main.async { [weak self] in
        guard let that = self, !that.disposed, that.textureId >= 0 else { return }
        // Textures must be marked as available from the main thread
        that.registry.textureFrameAvailable(that.textureId)
      }
    #endif
  }

  private var videoSize: CGSize {
    // fixed size
    if width != nil && height != nil {
      return CGSize(
        width: Double(width!),
        height: Double(height!)
      )
    }

    let params = MPVHelpers.getVideoOutParams(handle)
    return CGSize(
      width: Double(
        width ?? (params.rotate == 0 || params.rotate == 180
          ? params.dw
          : params.dh)
      ),
      height: Double(
        height ?? (params.rotate == 0 || params.rotate == 180
          ? params.dh
          : params.dw)
      )
    )
  }
}
