import CoreGraphics
import CoreVideo
import Foundation

#if canImport(Flutter)
  import Flutter
#elseif canImport(FlutterMacOS)
  import FlutterMacOS
#endif

// This class avoids data race when called from a thread
public class SafeResizableTexture:
  NSObject,
  FlutterTexture,
  ResizableTextureProtocol
{
  private let lock = NSRecursiveLock()
  private var child: ResizableTextureProtocol?

  init(_ child: ResizableTextureProtocol) {
    self.child = child
  }

  public var currentChild: ResizableTextureProtocol? {
    return locked {
      return child
    }
  }

  public func clearChild() {
    locked {
      self.child = nil
    }
  }

  public func replaceChild(_ newChild: ResizableTextureProtocol) {
    locked {
      self.child = newChild
    }
  }

  public func resize(_ size: CGSize) {
    return locked {
      child?.resize(size)
    }
  }

  public func render(_ size: CGSize) {
    return locked {
      child?.render(size)
    }
  }

  public func copyPixelBuffer() -> Unmanaged<CVPixelBuffer>? {
    return locked {
      return child?.copyPixelBuffer()
    }
  }

  private func locked<T>(do block: () -> T) -> T {
    lock.lock()
    defer {
      lock.unlock()
    }

    return block()
  }
}
