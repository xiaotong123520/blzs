import SwiftUI

// 自行实现的下雪特效：Canvas 按时间绘制雪花，不依赖第三方代码。
struct SnowfallView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private struct Flake { let x: Double; let speed: Double; let size: Double; let sway: Double; let phase: Double }
    // 三层视差：远层小而慢而淡，近层大而快，共约 90 片
    private let flakes: [Flake] = (0..<90).map { i in
        var rng = SeededRNG(seed: UInt64(i &* 2654435761 &+ 97))
        let layer = Double(i % 3) // 0 远 / 1 中 / 2 近
        return Flake(x: rng.next(), speed: 0.02 + layer * 0.025 + rng.next() * 0.03,
                     size: 1.0 + layer * 1.2 + rng.next() * 1.8, sway: 4 + layer * 6 + rng.next() * 10, phase: rng.next() * 6.28)
    }
    var body: some View {
        if reduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled {
            Color.clear.allowsHitTesting(false)
        } else {
        TimelineView(.animation) { timeline in
            Canvas { ctx, size in
                let t = timeline.date.timeIntervalSinceReferenceDate
                for f in flakes {
                    let y = ((f.phase / 6.28) + t * f.speed).truncatingRemainder(dividingBy: 1.1) - 0.05
                    let x = f.x * size.width + sin(t * 0.9 + f.phase) * f.sway
                    let r = f.size
                    ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y * size.height - r, width: r * 2, height: r * 2)),
                             with: .color(.white.opacity(0.45 + min(f.size, 5) / 5 * 0.45)))
                }
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
        }
    }
}
private struct SeededRNG {
    var state: UInt64
    init(seed: UInt64) { state = seed == 0 ? 1 : seed }
    mutating func next() -> Double {
        state ^= state << 13; state ^= state >> 7; state ^= state << 17
        return Double(state % 100000) / 100000.0
    }
}

// 自行绘制的圣诞帽：按头像右上红帽重做——大帽身、帽尖向右垂下、白球挂在帽尖，叠在图标右上角更探出。
struct ChristmasHatView: View {
    var size: CGFloat = 30
    var body: some View {
        Canvas { ctx, s in
            let w = s.width, h = s.height
            // 帽身：左下起，隆起成尖，再向右垂下（帽尖垂到右侧中部）
            var hat = Path()
            hat.move(to: CGPoint(x: w * 0.06, y: h * 0.80))
            hat.addCurve(to: CGPoint(x: w * 0.52, y: h * 0.06),
                         control1: CGPoint(x: w * 0.14, y: h * 0.38),
                         control2: CGPoint(x: w * 0.34, y: h * 0.12))
            hat.addCurve(to: CGPoint(x: w * 0.94, y: h * 0.44),
                         control1: CGPoint(x: w * 0.74, y: h * 0.04),
                         control2: CGPoint(x: w * 0.98, y: h * 0.20))
            hat.addCurve(to: CGPoint(x: w * 0.80, y: h * 0.80),
                         control1: CGPoint(x: w * 0.86, y: h * 0.58),
                         control2: CGPoint(x: w * 0.80, y: h * 0.68))
            hat.closeSubpath()
            ctx.fill(hat, with: .linearGradient(
                Gradient(colors: [Color(red: 0.92, green: 0.16, blue: 0.18),
                                  Color(red: 0.72, green: 0.06, blue: 0.10)]),
                startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: w, y: h)))
            // 垂尖折痕阴影
            var fold = Path()
            fold.move(to: CGPoint(x: w * 0.62, y: h * 0.16))
            fold.addQuadCurve(to: CGPoint(x: w * 0.84, y: h * 0.62),
                              control: CGPoint(x: w * 0.78, y: h * 0.34))
            fold.addQuadCurve(to: CGPoint(x: w * 0.66, y: h * 0.30),
                              control: CGPoint(x: w * 0.74, y: h * 0.46))
            fold.closeSubpath()
            ctx.fill(fold, with: .color(Color(red: 0.55, green: 0.04, blue: 0.07).opacity(0.35)))
            // 白帽檐：略倾斜的厚绒边
            var brimCtx = ctx
            brimCtx.translateBy(x: w * 0.44, y: h * 0.82)
            brimCtx.rotate(by: .degrees(-7))
            let brim = Path(roundedRect: CGRect(x: -w * 0.46, y: -h * 0.13, width: w * 0.92, height: h * 0.26),
                            cornerRadius: h * 0.13)
            brimCtx.fill(brim, with: .color(.white))
            brimCtx.stroke(brim, with: .color(.black.opacity(0.06)), lineWidth: 0.5)
            // 帽顶小雪堆
            var pile = Path()
            pile.move(to: CGPoint(x: w * 0.30, y: h * 0.20))
            pile.addQuadCurve(to: CGPoint(x: w * 0.52, y: h * 0.05),
                              control: CGPoint(x: w * 0.38, y: h * 0.02))
            pile.addQuadCurve(to: CGPoint(x: w * 0.68, y: h * 0.16),
                              control: CGPoint(x: w * 0.62, y: h * 0.04))
            pile.addQuadCurve(to: CGPoint(x: w * 0.30, y: h * 0.20),
                              control: CGPoint(x: w * 0.50, y: h * 0.26))
            pile.closeSubpath()
            ctx.fill(pile, with: .color(.white.opacity(0.95)))
            // 冬青叶 + 红果：帽檐左上方自绘
            for (angle, dx, dy) in [(-32.0, 0.16, 0.66), (18.0, 0.24, 0.62)] {
                var leafCtx = ctx
                leafCtx.translateBy(x: w * dx, y: h * dy)
                leafCtx.rotate(by: .degrees(angle))
                let leaf = Path(ellipseIn: CGRect(x: -w * 0.13, y: -h * 0.055,
                                                  width: w * 0.26, height: h * 0.11))
                leafCtx.fill(leaf, with: .color(Color(red: 0.10, green: 0.42, blue: 0.20)))
            }
            for (dx, dy) in [(0.20, 0.68), (0.26, 0.72), (0.21, 0.75)] {
                let r = w * 0.045
                ctx.fill(Path(ellipseIn: CGRect(x: w * dx - r, y: h * dy - r, width: r * 2, height: r * 2)),
                         with: .color(Color(red: 0.80, green: 0.08, blue: 0.12)))
            }
            // 白球：挂在垂下的帽尖上，更大、更靠右探出
            let pomR = w * 0.17
            let pom = Path(ellipseIn: CGRect(x: w * 0.94 - pomR, y: h * 0.46 - pomR,
                                             width: pomR * 2, height: pomR * 2))
            ctx.fill(pom, with: .radialGradient(
                Gradient(colors: [.white, Color(red: 0.88, green: 0.90, blue: 0.94)]),
                center: CGPoint(x: w * 0.88, y: h * 0.40), startRadius: 0, endRadius: pomR * 1.4))
        }
        .frame(width: size, height: size)
        .rotationEffect(.degrees(-14))
        .shadow(color: .black.opacity(0.20), radius: 2, y: 1)
        .allowsHitTesting(false)
    }
}

// 卡片顶部积雪：白色波浪雪堆，自行绘制，随下雪开关与节日窗口显示（调用处控制）。
struct SnowCapView: View {
    var body: some View {
        Canvas { ctx, s in
            let w = s.width, h = s.height
            var snow = Path()
            snow.move(to: CGPoint(x: w * 0.04, y: h * 0.95))
            snow.addQuadCurve(to: CGPoint(x: w * 0.22, y: h * 0.30),
                              control: CGPoint(x: w * 0.10, y: h * 0.05))
            snow.addQuadCurve(to: CGPoint(x: w * 0.42, y: h * 0.55),
                              control: CGPoint(x: w * 0.32, y: h * 0.95))
            snow.addQuadCurve(to: CGPoint(x: w * 0.62, y: h * 0.22),
                              control: CGPoint(x: w * 0.52, y: h * 0.02))
            snow.addQuadCurve(to: CGPoint(x: w * 0.80, y: h * 0.58),
                              control: CGPoint(x: w * 0.72, y: h * 0.90))
            snow.addQuadCurve(to: CGPoint(x: w * 0.96, y: h * 0.95),
                              control: CGPoint(x: w * 0.90, y: h * 0.25))
            snow.closeSubpath()
            ctx.fill(snow, with: .linearGradient(
                Gradient(colors: [.white, Color(red: 0.90, green: 0.93, blue: 0.97)]),
                startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: h)))
        }
        .frame(height: 16)
        .padding(.horizontal, 10)
        .shadow(color: .black.opacity(0.06), radius: 2, y: 1)
        .allowsHitTesting(false)
    }
}

// 节日窗口：热更新 config ui.festivalEnabled/Start/End 控制，默认 12-24 至 12-26
enum FestivalWindow {
    static func isActive(_ ui: RemoteConfig.UIConfig?) -> Bool {
        if ui?.festivalEnabled == false { return false }
        let cal = Calendar.current; let now = Date()
        let today = String(format: "%02d-%02d", cal.component(.month, from: now), cal.component(.day, from: now))
        let start = ui?.festivalStart ?? "12-24"
        let end = ui?.festivalEnd ?? "12-26"
        return today >= start && today <= end
    }
}
