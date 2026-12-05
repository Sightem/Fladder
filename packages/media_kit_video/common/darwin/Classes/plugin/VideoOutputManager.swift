#if canImport(Flutter)
  import Flutter
#elseif canImport(FlutterMacOS)
  import FlutterMacOS
#endif

#if os(iOS)
  import CoreGraphics
  import CoreVideo
#endif

public class VideoOutputManager: NSObject {
  private let registry: FlutterTextureRegistry
  private var videoOutputs = [Int64: VideoOutput]()

  #if os(iOS)
    private weak var pipManager: IosPipManager?
    private var activeHandle: Int64?

    init(registry: FlutterTextureRegistry, pipManager: IosPipManager?) {
      self.registry = registry
      self.pipManager = pipManager
    }
  #else
    init(registry: FlutterTextureRegistry) {
      self.registry = registry
    }
  #endif

  public func create(
    handle: Int64,
    configuration: VideoOutputConfiguration,
    textureUpdateCallback: @escaping VideoOutput.TextureUpdateCallback
  ) {
    #if os(iOS)
      let videoOutput = VideoOutput(
        handle: handle,
        configuration: configuration,
        registry: self.registry,
        pipManager: self.pipManager,
        textureUpdateCallback: textureUpdateCallback
      )
      self.videoOutputs[handle] = videoOutput
      self.activeHandle = handle
    #else
      let videoOutput = VideoOutput(
        handle: handle,
        configuration: configuration,
        registry: self.registry,
        textureUpdateCallback: textureUpdateCallback
      )
      self.videoOutputs[handle] = videoOutput
    #endif
  }

  public func setSize(
    handle: Int64,
    width: Int64?,
    height: Int64?
  ) {
    let videoOutput = self.videoOutputs[handle]
    if videoOutput == nil {
      return
    }

    videoOutput!.setSize(
      width: width,
      height: height
    )
  }

  public func destroy(
    handle: Int64
  ) {
    let videoOutput = self.videoOutputs[handle]
    if videoOutput == nil {
      return
    }

    self.videoOutputs[handle] = nil
    #if os(iOS)
      if self.activeHandle == handle {
        self.activeHandle = self.videoOutputs.keys.first
      }
    #endif
  }
}

#if os(iOS)
  extension VideoOutputManager: IosPipFrameSource {
    private var activeOutput: VideoOutput? {
      if let handle = activeHandle, let output = videoOutputs[handle] {
        return output
      }
      return videoOutputs.values.first
    }

    public func pipWillStart() {
      activeOutput?.pipWillStart()
    }

    public func pipDidStop() {
      activeOutput?.pipDidStop()
    }

    public func pipDidChangeRenderSize(_ size: CGSize) {
      activeOutput?.pipDidChangeRenderSize(size)
    }

    public func pipRequestCurrentPixelBuffer() -> CVPixelBuffer? {
      return activeOutput?.requestCurrentPixelBuffer()
    }
  }
#endif
