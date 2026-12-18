import CoreGraphics
import Foundation
import ImageIO

// Draw the two offset tide marks at each native icon size.
let resources = URL(fileURLWithPath: CommandLine.arguments[1])
let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".iconset")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
defer { try? FileManager.default.removeItem(at: folder) }

func draw(_ size: Int, _ scale: Int) throws {
    let pixels = size * scale
    let rgb = CGColorSpaceCreateDeviceRGB()
    guard let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw CocoaError(.fileWriteUnknown) }
    let factor = CGFloat(pixels) / 100
    context.scaleBy(x: factor, y: factor)
    let tile = CGPath(roundedRect: CGRect(x: 9, y: 9, width: 82, height: 82), cornerWidth: 20, cornerHeight: 20, transform: nil)
    context.addPath(tile)
    context.clip()
    let colors: [CGFloat] = [0.22, 0.8, 1, 1, 0.10, 0.42, 0.91, 1, 0.11, 0.13, 0.49, 1]
    let gradient = CGGradient(colorSpace: rgb, colorComponents: colors, locations: [0, 0.5, 1], count: 3)!
    context.drawLinearGradient(gradient, start: CGPoint(x: 18, y: 90), end: CGPoint(x: 78, y: 10), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    context.setLineCap(.round)
    context.setLineWidth(6)
    for y: CGFloat in [42, 58] {
        context.setStrokeColor(red: 1, green: 1, blue: 1, alpha: y == 42 ? 0.8 : 1)
        context.move(to: CGPoint(x: 24, y: y))
        context.addCurve(to: CGPoint(x: 76, y: y), control1: CGPoint(x: 40, y: y + 16), control2: CGPoint(x: 60, y: y - 16))
        context.strokePath()
    }
    let url = folder.appending(path: "icon_\(size)x\(size)" + (scale == 2 ? "@2x.png" : ".png"))
    guard let image = context.makeImage(),
          let output = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)
    else { throw CocoaError(.fileWriteUnknown) }
    CGImageDestinationAddImage(output, image, nil)
    guard CGImageDestinationFinalize(output) else { throw CocoaError(.fileWriteUnknown) }
}

for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] { try draw(size, scale) }
}
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", folder.path, "-o", resources.appending(path: "Tuckbar.icns").path]
try tool.run()
tool.waitUntilExit()
guard tool.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
