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
  private let disposedLock = NSLock()
  private var _disposed: Bool = false

  private var isDisposed: Bool {
    get {
      disposedLock.lock()
      defer { disposedLock.unlock() }
      return _disposed
    }
    set {
      disposedLock.lock()
      _disposed = newValue
      disposedLock.unlock()
    }
  }

  #if os(iOS)
    private weak var pipManager: IosPipManager?
    private var isPipActive: Bool = false
    private var isAppBackgrounded: Bool = false
    private var pipHandoffDeadline: TimeInterval = 0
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
      // Keep a single libmpv render context that can feed PiP while iOS suspends OpenGL.
      // VideoToolbox decoding is configured independently by the player.
      enableHardwareAcceleration = false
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
    isDisposed = true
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
    if enableHardwareAcceleration {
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
      guard let that = self, !that.isDisposed else {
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
      worker.enqueue {
        self.isPipActive = true
        self._updateCallback()
      }
    }

    public func pipDidStop() {
      worker.enqueue {
        self.isPipActive = false
        self._updateCallback()
      }
    }

    public func pipDidChangeRenderSize(_ size: CGSize) {
      worker.enqueue {
        self.pipPreferredRenderSize = size
      }
    }

    public func requestPipFrame() {
      worker.enqueue {
        self.lastPipPreviewPushTime = 0
        self._updateCallback()
      }
    }

    @objc private func handleDidEnterBackground() {
      worker.enqueue {
        self.isAppBackgrounded = true
        // AVKit can deliver willStart after the scene has already entered the background.
        self.pipHandoffDeadline = ProcessInfo.processInfo.systemUptime + 2
      }
    }

    @objc private func handleDidBecomeActive() {
      worker.enqueue {
        self.isAppBackgrounded = false
        self._updateCallback()
      }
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
    if isDisposed {
      return
    }

    #if os(iOS)
      if isAppBackgrounded && !isPipActive &&
          (pipManager?.isPreparingAutomaticStart != true || ProcessInfo.processInfo.systemUptime >= pipHandoffDeadline) {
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
          guard let that = self, !that.isDisposed, that.textureId >= 0 else { return }
          // textureUpdateCallback must run on the main thread
          that.textureUpdateCallback(that.textureId, sourceSize)
        }
      }
    }

    if isDisposed {
      return
    }

    tex.render(renderSize)

    #if os(iOS)
      if let pip = pipManager {
        if isPipActive || pip.isPreparingAutomaticStart {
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
          guard let that = self, !that.isDisposed, that.textureId >= 0 else { return }
          // Textures must be marked as available from the main thread
          that.registry.textureFrameAvailable(that.textureId)
        }
      }
    #else
      DispatchQueue.main.async { [weak self] in
        guard let that = self, !that.isDisposed, that.textureId >= 0 else { return }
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
