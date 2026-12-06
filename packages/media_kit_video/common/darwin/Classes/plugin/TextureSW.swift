import CoreGraphics
import CoreVideo
import Foundation

#if SWIFT_PACKAGE
  import Mpv
#endif

#if canImport(Flutter)
  import Flutter
#elseif canImport(FlutterMacOS)
  import FlutterMacOS
#endif

public class TextureSW: NSObject, FlutterTexture, ResizableTextureProtocol {
  public typealias UpdateCallback = () -> Void

  private let handle: OpaquePointer
  private let updateCallback: UpdateCallback
  private var renderContext: OpaquePointer?
  private var buffers: TextureSWContext?
  private var completedFrame: CVPixelBuffer?

  init(
    handle: OpaquePointer,
    updateCallback: @escaping UpdateCallback
  ) {
    self.handle = handle
    self.updateCallback = updateCallback

    super.init()

    self.initMPV()
  }

  deinit {
    disposeMPV()
  }

  public func dispose() {
    disposeMPV()
  }

  public func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
    guard let frame = completedFrame else { return nil }
    return Unmanaged.passRetained(frame)
  }

  private func initMPV() {
    let status = MPV_RENDER_API_TYPE_SW.withCString { api in
      var params = [
        mpv_render_param(type: MPV_RENDER_PARAM_API_TYPE, data: UnsafeMutableRawPointer(mutating: api)),
        mpv_render_param(type: MPV_RENDER_PARAM_INVALID, data: nil),
      ]
      return mpv_render_context_create(&renderContext, handle, &params)
    }
    MPVHelpers.checkError(status)

    mpv_render_context_set_update_callback(
      renderContext,
      { (ctx) in
        guard let ctx = ctx else { return }
        let that = Unmanaged<TextureSW>.fromOpaque(ctx).takeUnretainedValue()
        that.updateCallback()
      },
      UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
    )
  }

  private func disposeMPV() {
    guard let ctx = renderContext else { return }
    renderContext = nil
    mpv_render_context_set_update_callback(ctx, nil, nil)
    mpv_render_context_free(ctx)
  }

  public func resize(_ size: CGSize) {
    if size.width == 0 || size.height == 0 {
      return
    }

    NSLog("TextureSW: resize: \(size.width)x\(size.height)")
    buffers = TextureSWContext(size: size)
  }

  public func render(_ size: CGSize) {
    guard let renderContext = renderContext else {
      return
    }
    guard let buffer = buffers?.nextBuffer(),
          CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess else { return }
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    guard let base = CVPixelBufferGetBaseAddress(buffer) else { return }

    var dimensions = (Int32(size.width), Int32(size.height))
    var stride = CVPixelBufferGetBytesPerRow(buffer)
    #if os(iOS)
      // mpv 0.36 needs zimg to composite subtitles onto a target with alpha.
      // The iOS build omits zimg, so render opaque video into the same byte layout.
      let pixelFormat = "bgr0"
    #else
      let pixelFormat = "bgra"
    #endif
    let status = withUnsafeMutablePointer(to: &dimensions) { sizePtr in
      withUnsafeMutablePointer(to: &stride) { stridePtr in
        pixelFormat.withCString { format in
          var params = [
            mpv_render_param(type: MPV_RENDER_PARAM_SW_SIZE, data: UnsafeMutableRawPointer(sizePtr)),
            mpv_render_param(type: MPV_RENDER_PARAM_SW_FORMAT, data: UnsafeMutableRawPointer(mutating: format)),
            mpv_render_param(type: MPV_RENDER_PARAM_SW_STRIDE, data: UnsafeMutableRawPointer(stridePtr)),
            mpv_render_param(type: MPV_RENDER_PARAM_SW_POINTER, data: base),
            mpv_render_param(type: MPV_RENDER_PARAM_INVALID, data: nil),
          ]
          return mpv_render_context_render(renderContext, &params)
        }
      }
    }

    guard status >= 0 else { return }
    #if os(iOS)
      // mpv leaves the fourth byte of BGR0 undefined. Flutter and PiP read it as alpha.
      guard TextureSWContext.setOpaqueAlpha(base, width: Int(dimensions.0), height: Int(dimensions.1),
                                            rowBytes: stride) else { return }
    #endif
    completedFrame = buffer
  }
}
