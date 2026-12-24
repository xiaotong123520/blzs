import AppKit
import CoreGraphics

let output = CommandLine.arguments[1]
let context = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8,
                        bytesPerRow: 4096, space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
let colors = [CGColor(red: 0.01, green: 0.47, blue: 0.96, alpha: 1),
              CGColor(red: 0.17, green: 0.79, blue: 0.99, alpha: 1)] as CFArray
let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 1024, y: 1024), options: [])
let glass = CGPath(roundedRect: CGRect(x: 138, y: 177, width: 748, height: 670), cornerWidth: 190, cornerHeight: 190, transform: nil)
context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -15), blur: 35, color: CGColor(gray: 0, alpha: 0.08))
context.addPath(glass)
context.setFillColor(CGColor(gray: 1, alpha: 0.17))
context.fillPath()
context.restoreGState()
context.addPath(glass)
context.setStrokeColor(CGColor(gray: 1, alpha: 0.5))
context.setLineWidth(3)
context.strokePath()

func bubble(_ rectangle: CGRect, tail: CGFloat, alpha: CGFloat) {
    let path = CGMutablePath()
    path.addRoundedRect(in: rectangle, cornerWidth: 72, cornerHeight: 72)
    path.move(to: CGPoint(x: tail, y: rectangle.minY + 3))
    path.addLine(to: CGPoint(x: tail + 4, y: rectangle.minY - 60))
    path.addLine(to: CGPoint(x: tail + 78, y: rectangle.minY + 4))
    path.closeSubpath()
    context.addPath(path)
    context.setFillColor(CGColor(gray: 1, alpha: alpha))
    context.fillPath()
}
bubble(CGRect(x: 254, y: 330, width: 355, height: 270), tail: 294, alpha: 0.68)
context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -12), blur: 22, color: CGColor(red: 0.0, green: 0.4, blue: 0.8, alpha: 0.14))
bubble(CGRect(x: 400, y: 446, width: 365, height: 270), tail: 643, alpha: 0.98)
context.restoreGState()
context.setFillColor(CGColor(red: 0.06, green: 0.59, blue: 0.94, alpha: 0.9))
for x in [492.0, 575.0, 658.0] {
    context.fillEllipse(in: CGRect(x: x, y: 564, width: 25, height: 25))
}
context.setFillColor(CGColor(gray: 1, alpha: 0.9))
context.fillEllipse(in: CGRect(x: 764, y: 750, width: 25, height: 25))
let bitmap = NSBitmapImageRep(cgImage: context.makeImage()!)
try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: output))
