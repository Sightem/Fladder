import CoreGraphics
import CoreVideo
import Foundation

// Stand in for Flutter's texture protocol when running against the host Apple SDK.
public protocol FlutterTexture {
  func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>?
}

private final class PausableRenderer: NSObject, ResizableTextureProtocol {
  let rendering = DispatchSemaphore(value: 0)
  let resume = DispatchSemaphore(value: 0)
  let pool: TextureSWContext
  var frame: CVPixelBuffer?

  init(size: CGSize) {
    pool = TextureSWContext(size: size)!
  }

  func resize(_ size: CGSize) {}

  func render(_ size: CGSize) {
    if frame != nil {
      rendering.signal()
      resume.wait()
    }
    frame = pool.nextBuffer()
  }

  func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
    guard let frame = frame else { return nil }
    return Unmanaged.passRetained(frame)
  }
}

@main
private struct TextureHandoffTest {
  static func checkOpaqueSubtitledFrame() {
    // Two pixels per row and four padding bytes, as with a padded CVPixelBuffer.
    let row: [UInt8] = [1, 2, 3, 0, 4, 5, 6, 127, 7, 8, 9, 10]
    var frame = row + row
    frame.withUnsafeMutableBytes { bytes in
      precondition(TextureSWContext.setOpaqueAlpha(bytes.baseAddress!, width: 2, height: 2, rowBytes: row.count))
    }
    let expected: [UInt8] = [1, 2, 3, 255, 4, 5, 6, 255, 7, 8, 9, 10]
    precondition(frame == expected + expected)
  }

  static func main() {
    checkOpaqueSubtitledFrame()

    let size = CGSize(width: 64, height: 32)
    let renderer = PausableRenderer(size: size)
    let texture = SafeResizableTexture(renderer)
    precondition(texture.copyPixelBuffer() == nil)
    texture.render(size)
    let first = texture.copyPixelBuffer()!.takeRetainedValue()

    let finished = DispatchSemaphore(value: 0)
    DispatchQueue.global().async {
      texture.render(size)
      finished.signal()
    }
    precondition(renderer.rendering.wait(timeout: .now() + 5) == .success)

    let read = DispatchSemaphore(value: 0)
    DispatchQueue.global().async {
      precondition(texture.copyPixelBuffer()?.takeRetainedValue() === first)
      read.signal()
    }
    let readDuringRender = read.wait(timeout: .now() + 5)
    renderer.resume.signal()
    precondition(readDuringRender == .success, "Flutter waited for the render worker")
    precondition(finished.wait(timeout: .now() + 5) == .success)
    precondition(texture.copyPixelBuffer()!.takeRetainedValue() !== first)
    texture.clearChild()
    precondition(texture.copyPixelBuffer() == nil)

    let pool = TextureSWContext(size: size)!
    var held = (0..<6).map { _ in pool.nextBuffer()! }
    precondition(Set(held.map { ObjectIdentifier($0) }).count == held.count)
    precondition(pool.nextBuffer() == nil)
    held.removeLast()
    precondition(pool.nextBuffer() != nil)
  }
}
