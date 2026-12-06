import CoreGraphics
import CoreVideo
import Foundation

#if canImport(Flutter)
  import Flutter
#elseif canImport(FlutterMacOS)
  import FlutterMacOS
#endif

// VideoOutput confines the renderer to its worker. Flutter reads the latest completed frame on its raster thread.
public class SafeResizableTexture:
  NSObject,
  FlutterTexture,
  ResizableTextureProtocol
{
  private let lock = NSLock()
  private var latestFrame: CVPixelBuffer?
  private var child: ResizableTextureProtocol?

  init(_ child: ResizableTextureProtocol) {
    self.child = child
  }

  public func clearChild() {
    // Dispose while the child is still strongly retained so mpv cannot invoke
    // its unretained update callback during Swift deinit.
    let current = child
    current?.dispose()
    child = nil
    publish(nil)
  }

  public func resize(_ size: CGSize) {
    child?.resize(size)
  }

  public func render(_ size: CGSize) {
    guard let child = child else { return }
    child.render(size)
    if let frame = child.copyPixelBuffer() {
      publish(frame.takeRetainedValue())
    }
  }

  private func publish(_ frame: CVPixelBuffer?) {
    lock.lock()
    latestFrame = frame
    lock.unlock()
  }

  public func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
    lock.lock()
    defer { lock.unlock() }
    guard let frame = latestFrame else { return nil }
    return Unmanaged.passRetained(frame)
  }
}
