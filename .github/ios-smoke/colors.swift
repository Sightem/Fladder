import AppKit
import Foundation
let path = CommandLine.arguments[1]
let bitmap = NSBitmapImageRep(data: try Data(contentsOf: URL(fileURLWithPath: path)))!
var red = 0, blue = 0
for y in stride(from: 0, to: bitmap.pixelsHigh, by: 12) {
  for x in stride(from: 0, to: bitmap.pixelsWide, by: 12) {
    guard let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
    if c.redComponent > 0.8 && c.greenComponent < 0.2 && c.blueComponent < 0.2 { red += 1 }
    if c.blueComponent > 0.8 && c.greenComponent < 0.2 && c.redComponent < 0.2 { blue += 1 }
  }
}
print(red >= 100 && red > blue ? "red" : blue >= 100 ? "blue" : "missing")
