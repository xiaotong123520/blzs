import SwiftUI

// 使用矢量轮廓绘制 X 标识，保持黑底白色字形。
struct XBrandMark: Shape {
    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 24
        let origin = CGPoint(x: rect.midX - 12 * scale, y: rect.midY - 12 * scale)
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: origin.x + x * scale, y: origin.y + y * scale)
        }
        var path = Path()
        path.move(to: point(18.901, 1.153))
        let outline: [(CGFloat, CGFloat)] = [
            (22.581, 1.153), (14.541, 10.343), (24, 22.846),
            (16.594, 22.846), (10.794, 15.262), (4.154, 22.846),
            (0.474, 22.846), (9.074, 13.011), (0, 1.154),
            (7.594, 1.154), (12.837, 8.086)
        ]
        for pair in outline { path.addLine(to: point(pair.0, pair.1)) }
        path.closeSubpath()
        path.move(to: point(17.611, 20.647))
        path.addLine(to: point(19.65, 20.647))
        path.addLine(to: point(6.487, 3.24))
        path.addLine(to: point(4.3, 3.24))
        path.closeSubpath()
        return path
    }
}

struct XBrandIcon: View {
    @AppStorage("snowEnabled") private var snowEnabled = true
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    var size: CGFloat = 62
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.23, style: .continuous).fill(.black)
            XBrandMark().fill(.white, style: FillStyle(eoFill: true)).padding(size * 0.23)
        }
        .frame(width: size, height: size)
        .overlay(RoundedRectangle(cornerRadius: size * 0.23, style: .continuous)
            .stroke(.white.opacity(0.12), lineWidth: 0.5))
        .overlay(alignment: .topTrailing) {
            if snowEnabled && FestivalWindow.isActive(HotUpdateStore.shared.ui) {
                ChristmasHatView(size: size * 0.54).offset(x: size * 0.24, y: -size * 0.26)
            }
        }
        .accessibilityLabel("X")
    }
}
