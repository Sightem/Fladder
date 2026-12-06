import Accelerate
import CoreGraphics
import CoreVideo
import Foundation

// The pool reuses a surface only after Flutter and PiP have released it.
final class TextureSWContext {
  private let pool: CVPixelBufferPool
  private let allocationLimit = [kCVPixelBufferPoolAllocationThresholdKey: 6] as CFDictionary

  init?(size: CGSize) {
    let attributes: [CFString: Any] = [
      kCVPixelBufferWidthKey: Int(size.width),
      kCVPixelBufferHeightKey: Int(size.height),
      kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
      kCVPixelBufferMetalCompatibilityKey: true,
      kCVBufferPropagatedAttachmentsKey: [
        kCVImageBufferColorPrimariesKey: kCVImageBufferColorPrimaries_ITU_R_709_2,
        kCVImageBufferTransferFunctionKey: kCVImageBufferTransferFunction_ITU_R_709_2,
      ],
      kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary,
    ]
    var pool: CVPixelBufferPool?
    guard CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &pool) == kCVReturnSuccess,
          let pool = pool else { return nil }
    self.pool = pool
  }

  static func setOpaqueAlpha(_ base: UnsafeMutableRawPointer, width: Int, height: Int, rowBytes: Int) -> Bool {
    var source = vImage_Buffer(data: base, height: vImagePixelCount(height), width: vImagePixelCount(width),
                               rowBytes: rowBytes)
    var destination = source
    return vImageOverwriteChannelsWithScalar_ARGB8888(255, &source, &destination, 0x1,
                                                      vImage_Flags(kvImageNoFlags)) == kvImageNoError
  }

  func nextBuffer() -> CVPixelBuffer? {
    var buffer: CVPixelBuffer?
    let status = CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool, allocationLimit, &buffer)
    return status == kCVReturnSuccess ? buffer : nil
  }
}
