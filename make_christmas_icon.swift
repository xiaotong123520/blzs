import AppKit
import CoreGraphics

// 圣诞主题应用图标：酒红底 + 玻璃气泡戴圣诞帽 + 积雪雪点。自行绘制，构建时生成 PNG。
let output = CommandLine.arguments[1]
let context = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8,
                        bytesPerRow: 4096, space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
// 酒红渐变底
let colors = [CGColor(red: 0.30, green: 0.02, blue: 0.07, alpha: 1),
              CGColor(red: 0.58, green: 0.06, blue: 0.13, alpha: 1)] as CFArray
let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 1024), end: CGPoint(x: 1024, y: 0), options: [])
// 背景雪点
for i in 0..<90 {
    let x = Double((i * 373 + 91) % 1000 + 12)
    let y = Double((i * 613 + 47) % 1000 + 12)
    let r = Double(3 + (i * 7) % 9)
    context.setFillColor(CGColor(gray: 1, alpha: 0.25 + Double(i % 5) * 0.13))
    context.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
}
// 玻璃面板
let glass = CGPath(roundedRect: CGRect(x: 138, y: 150, width: 748, height: 670), cornerWidth: 190, cornerHeight: 190, transform: nil)
context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -15), blur: 35, color: CGColor(gray: 0, alpha: 0.18))
context.addPath(glass)
context.setFillColor(CGColor(gray: 1, alpha: 0.15))
context.fillPath()
context.restoreGState()
context.addPath(glass)
context.setStrokeColor(CGColor(gray: 1, alpha: 0.5))
context.setLineWidth(3)
context.strokePath()
// 面板顶部积雪：不透明波浪雪堆
let cap = CGMutablePath()
cap.move(to: CGPoint(x: 190, y: 790))
cap.addQuadCurve(to: CGPoint(x: 340, y: 845), control: CGPoint(x: 260, y: 875))
cap.addQuadCurve(to: CGPoint(x: 500, y: 812), control: CGPoint(x: 420, y: 780))
cap.addQuadCurve(to: CGPoint(x: 660, y: 850), control: CGPoint(x: 580, y: 882))
cap.addQuadCurve(to: CGPoint(x: 840, y: 795), control: CGPoint(x: 760, y: 825))
cap.addQuadCurve(to: CGPoint(x: 660, y: 772), control: CGPoint(x: 750, y: 748))
cap.addQuadCurve(to: CGPoint(x: 500, y: 785), control: CGPoint(x: 580, y: 758))
cap.addQuadCurve(to: CGPoint(x: 340, y: 770), control: CGPoint(x: 420, y: 748))
cap.addQuadCurve(to: CGPoint(x: 190, y: 790), control: CGPoint(x: 260, y: 755))
cap.closeSubpath()
context.addPath(cap)
context.setFillColor(CGColor(gray: 1, alpha: 1))
context.fillPath()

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
bubble(CGRect(x: 254, y: 300, width: 355, height: 270), tail: 294, alpha: 0.62)
context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -12), blur: 22, color: CGColor(red: 0.25, green: 0.0, blue: 0.05, alpha: 0.25))
bubble(CGRect(x: 400, y: 416, width: 365, height: 270), tail: 643, alpha: 0.98)
context.restoreGState()
context.setFillColor(CGColor(red: 0.58, green: 0.06, blue: 0.13, alpha: 0.95))
for x in [492.0, 575.0, 658.0] {
    context.fillEllipse(in: CGRect(x: x, y: 534, width: 25, height: 25))
}
// 圣诞帽：戴在右上气泡上，大帽身、帽尖向右垂下、白球、冬青红果
let hat = CGMutablePath()
hat.move(to: CGPoint(x: 520, y: 700))
hat.addCurve(to: CGPoint(x: 760, y: 985), control1: CGPoint(x: 560, y: 850), control2: CGPoint(x: 650, y: 950))
hat.addCurve(to: CGPoint(x: 955, y: 820), control1: CGPoint(x: 880, y: 990), control2: CGPoint(x: 970, y: 900))
hat.addCurve(to: CGPoint(x: 880, y: 700), control1: CGPoint(x: 920, y: 760), control2: CGPoint(x: 900, y: 720))
hat.closeSubpath()
context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -10), blur: 18, color: CGColor(gray: 0, alpha: 0.25))
context.addPath(hat)
context.setFillColor(CGColor(red: 0.85, green: 0.10, blue: 0.14, alpha: 1))
context.fillPath()
context.restoreGState()
// 帽顶积雪
let pile = CGMutablePath()
pile.move(to: CGPoint(x: 640, y: 920))
pile.addQuadCurve(to: CGPoint(x: 760, y: 982), control: CGPoint(x: 690, y: 985))
pile.addQuadCurve(to: CGPoint(x: 855, y: 945), control: CGPoint(x: 815, y: 985))
pile.addQuadCurve(to: CGPoint(x: 640, y: 920), control: CGPoint(x: 750, y: 905))
pile.closeSubpath()
context.addPath(pile)
context.setFillColor(CGColor(gray: 1, alpha: 1))
context.fillPath()
// 白帽檐（略倾斜）
context.saveGState()
context.translateBy(x: 700, y: 692)
context.rotate(by: 7 * CGFloat.pi / 180)
let brim = CGPath(roundedRect: CGRect(x: -215, y: -48, width: 430, height: 96), cornerWidth: 48, cornerHeight: 48, transform: nil)
context.addPath(brim)
context.setFillColor(CGColor(gray: 1, alpha: 1))
context.fillPath()
context.restoreGState()
// 冬青叶 + 红果
context.setFillColor(CGColor(red: 0.10, green: 0.42, blue: 0.20, alpha: 1))
for (cx, cy, angle) in [(560.0, 740.0, -0.6), (605.0, 758.0, 0.35)] {
    context.saveGState()
    context.translateBy(x: cx, y: cy)
    context.rotate(by: CGFloat(angle))
    context.fillEllipse(in: CGRect(x: -62, y: -20, width: 124, height: 40))
    context.restoreGState()
}
context.setFillColor(CGColor(red: 0.80, green: 0.08, blue: 0.12, alpha: 1))
for (cx, cy) in [(578.0, 722.0), (612.0, 730.0), (592.0, 700.0)] {
    context.fillEllipse(in: CGRect(x: cx - 17, y: cy - 17, width: 34, height: 34))
}
// 白球挂在垂下的帽尖
context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -8), blur: 14, color: CGColor(gray: 0, alpha: 0.22))
context.setFillColor(CGColor(gray: 1, alpha: 1))
context.fillEllipse(in: CGRect(x: 955 - 72, y: 812 - 72, width: 144, height: 144))
context.restoreGState()

let bitmap = NSBitmapImageRep(cgImage: context.makeImage()!)
try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: output))
