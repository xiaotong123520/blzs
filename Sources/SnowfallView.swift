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
                    let x = CGFloat(f.x) * size.width + CGFloat(sin(t * 0.9 + f.phase) * f.sway)
                    let r = CGFloat(f.size)
                    ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: CGFloat(y) * size.height - r, width: r * 2, height: r * 2)),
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
            ctx.fill(pile, with: .color(.white))
            // 冬青叶 + 红果：帽檐左上方自绘
            for (angle, dx, dy) in [(-32.0, 0.16, 0.66), (18.0, 0.24, 0.62)] {
                var leafCtx = ctx
                leafCtx.translateBy(x: w * CGFloat(dx), y: h * CGFloat(dy))
                leafCtx.rotate(by: .degrees(angle))
                let leaf = Path(ellipseIn: CGRect(x: -w * 0.13, y: -h * 0.055,
                                                  width: w * 0.26, height: h * 0.11))
                leafCtx.fill(leaf, with: .color(Color(red: 0.10, green: 0.42, blue: 0.20)))
            }
            for (dx, dy) in [(0.20, 0.68), (0.26, 0.72), (0.21, 0.75)] {
                let r = w * 0.045
                ctx.fill(Path(ellipseIn: CGRect(x: w * CGFloat(dx) - r, y: h * CGFloat(dy) - r, width: r * 2, height: r * 2)),
                         with: .color(Color(red: 0.80, green: 0.08, blue: 0.12)))
            }
            // 白球：挂在垂下的帽尖上，更大、更靠右探出
            let pomR = w * 0.17
            let pom = Path(ellipseIn: CGRect(x: w * 0.82 - pomR, y: h * 0.46 - pomR,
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

// 卡片顶部积雪：加厚不透明波浪雪堆 + 雪点，自行绘制，随下雪开关与节日窗口显示（调用处控制）。
// 落雪雪点飘到卡片顶后停留一会儿再淡出，循环往复；减弱动态/低电量时只留静态积雪。
struct SnowCapView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // 每卡雪点种子（调用处按卡片标识传入）：同卡稳定不乱跳，不同卡位置/周期/相位错开，不再全同步。
    private let seed: UInt64
    // 由种子导出的整卡相位偏移（0..<1 个周期），叠加到每个落点雪点的相位上。
    private let phaseOffset: Double
    // 落点雪点：横向位置、停留高度、周期、相位、大小（种子固定）
    private struct Landing { let x: Double; let landY: Double; let cycle: Double; let phase: Double; let r: Double }
    private let landings: [Landing]
    init(seed: UInt64 = 0) {
        self.seed = seed
        phaseOffset = Double((seed >> 16) % 10000) / 10000.0
        landings = (0..<16).map { i in
            var rng = SeededRNG(seed: UInt64(i &* 40503 &+ 12345) &+ seed &* 0x9E3779B97F4A7C15)
            return Landing(x: 0.05 + rng.next() * 0.90,
                           landY: 0.34 + rng.next() * 0.22,
                           cycle: 6.0 + rng.next() * 3.5,
                           phase: rng.next(),
                           r: 1.6 + rng.next() * 1.9)
        }
    }
    var body: some View {
        Group {
            if reduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled {
                Canvas { ctx, s in drawCap(ctx, s, time: nil) }
            } else {
                TimelineView(.animation) { timeline in
                    Canvas { ctx, s in
                        drawCap(ctx, s, time: timeline.date.timeIntervalSinceReferenceDate)
                    }
                }
            }
        }
        .frame(height: 38)
        .padding(.horizontal, 6)
        .shadow(color: .black.opacity(0.10), radius: 3, y: 2)
        .allowsHitTesting(false)
    }

    private func capPath(w: CGFloat, h: CGFloat, lift: CGFloat) -> Path {
        // 厚雪堆：多个波浪峰，下沿扇贝形垂边，整体压在卡片顶边上
        var snow = Path()
        snow.move(to: CGPoint(x: w * 0.015, y: h * 0.98 - lift))
        snow.addQuadCurve(to: CGPoint(x: w * 0.16, y: h * 0.52 - lift),
                          control: CGPoint(x: w * 0.05, y: h * 0.34 - lift))
        snow.addQuadCurve(to: CGPoint(x: w * 0.34, y: h * 0.68 - lift),
                          control: CGPoint(x: w * 0.25, y: h * 0.98 - lift))
        snow.addQuadCurve(to: CGPoint(x: w * 0.53, y: h * 0.42 - lift),
                          control: CGPoint(x: w * 0.43, y: h * 0.28 - lift))
        snow.addQuadCurve(to: CGPoint(x: w * 0.70, y: h * 0.66 - lift),
                          control: CGPoint(x: w * 0.62, y: h * 0.96 - lift))
        snow.addQuadCurve(to: CGPoint(x: w * 0.86, y: h * 0.48 - lift),
                          control: CGPoint(x: w * 0.78, y: h * 0.30 - lift))
        snow.addQuadCurve(to: CGPoint(x: w * 0.985, y: h * 0.98 - lift),
                          control: CGPoint(x: w * 0.95, y: h * 0.55 - lift))
        // 下沿扇贝垂边（从右往左）
        snow.addQuadCurve(to: CGPoint(x: w * 0.86, y: h * 0.94 - lift),
                          control: CGPoint(x: w * 0.92, y: h * 1.06 - lift))
        snow.addQuadCurve(to: CGPoint(x: w * 0.70, y: h * 0.90 - lift),
                          control: CGPoint(x: w * 0.78, y: h * 1.04 - lift))
        snow.addQuadCurve(to: CGPoint(x: w * 0.53, y: h * 0.95 - lift),
                          control: CGPoint(x: w * 0.62, y: h * 1.07 - lift))
        snow.addQuadCurve(to: CGPoint(x: w * 0.34, y: h * 0.90 - lift),
                          control: CGPoint(x: w * 0.44, y: h * 1.04 - lift))
        snow.addQuadCurve(to: CGPoint(x: w * 0.16, y: h * 0.94 - lift),
                          control: CGPoint(x: w * 0.25, y: h * 1.05 - lift))
        snow.closeSubpath()
        return snow
    }

    private func drawCap(_ ctx: GraphicsContext, _ s: CGSize, time: Double?) {
        let w = s.width, h = s.height
        // 底层阴影雪：略低一层的不透明蓝灰，给雪堆厚度
        ctx.fill(capPath(w: w, h: h, lift: -3),
                 with: .color(Color(red: 0.82, green: 0.88, blue: 0.95)))
        // 主雪堆：纯白不透明
        ctx.fill(capPath(w: w, h: h, lift: 0), with: .color(.white))
        // 雪堆上的雪点：浅蓝小点 + 白色高光点，种子随卡片标识错开（同卡固定，不同卡不重样）
        for i in 0..<42 {
            var rng = SeededRNG(seed: UInt64(i &* 2246822519 &+ 77) &+ seed &* 0xC2B2AE3D27D4EB4F)
            let x = CGFloat(0.04 + rng.next() * 0.92) * w
            let y = CGFloat(0.48 + rng.next() * 0.42) * h
            let r = CGFloat(0.9 + rng.next() * 1.5)
            let dot = Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
            ctx.fill(dot, with: .color(i % 3 == 0
                ? Color(red: 0.78, green: 0.86, blue: 0.96)
                : Color(red: 0.93, green: 0.96, blue: 1.0)))
        }
        // 落雪停留淡出：飘落（0–20%）→ 落在卡片顶停留（20–82%）→ 淡出（82–100%）
        // 白雪堆上纯白落点看不见（白上白）：落定后加浅蓝投影 + 描边勾出轮廓，
        // 淡出时填充/投影/描边同步变淡并微缩，停留与消失在白底上都看得清。
        guard let time else { return }
        for flake in landings {
            let p = ((time / flake.cycle) + flake.phase + phaseOffset).truncatingRemainder(dividingBy: 1)
            let landY = CGFloat(flake.landY) * h
            let y: CGFloat
            let opacity: Double
            var scale = 1.0
            if p < 0.20 {
                let q = p / 0.20
                y = -4 + (landY + 4) * CGFloat(q * q * (3 - 2 * q)) // 缓入缓出落下
                opacity = 0.95
            } else if p < 0.82 {
                y = landY
                opacity = 1
                scale = 1.25 // 落定后摊开一点，像积住的雪点
            } else {
                let q = (p - 0.82) / 0.18
                y = landY
                opacity = 1 - q
                scale = 1.25 - 0.45 * q // 淡出时微缩，消失过程更明显
            }
            let x = CGFloat(flake.x) * w + (p < 0.20 ? CGFloat(sin(time * 1.6 + (flake.phase + phaseOffset) * 6.28) * 3) : 0)
            let r = CGFloat(flake.r * scale)
            let landed = p >= 0.20
            // 浅蓝投影：略放大并向下偏移，落定后更实，把白落点从白雪堆上托出来
            let shadowR = r * 1.15
            ctx.fill(Path(ellipseIn: CGRect(x: x - shadowR, y: y - shadowR * 0.75 + 1.4,
                                            width: shadowR * 2, height: shadowR * 1.5)),
                     with: .color(Color(red: 0.58, green: 0.72, blue: 0.92)
                        .opacity((landed ? 0.50 : 0.28) * opacity)))
            let flakePath = Path(ellipseIn: CGRect(x: x - r, y: y - r * 0.75, width: r * 2, height: r * 1.5))
            ctx.fill(flakePath,
                     with: .color(Color(red: 0.96, green: 0.985, blue: 1.0).opacity(opacity)))
            ctx.stroke(flakePath,
                       with: .color(Color(red: 0.62, green: 0.76, blue: 0.94)
                        .opacity((landed ? 0.90 : 0.55) * opacity)),
                       lineWidth: 0.8)
        }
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
