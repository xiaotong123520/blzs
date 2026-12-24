import SwiftUI

// 自行实现的下雪特效：Canvas 按时间绘制雪花，不依赖第三方代码。
struct SnowfallView: View {
    private struct Flake { let x: Double; let speed: Double; let size: Double; let sway: Double; let phase: Double }
    private let flakes: [Flake] = (0..<90).map { i in
        var rng = SeededRNG(seed: UInt64(i &* 2654435761 &+ 97))
        return Flake(x: rng.next(), speed: 0.03 + rng.next() * 0.07,
                     size: 1.5 + rng.next() * 3.5, sway: 6 + rng.next() * 18, phase: rng.next() * 6.28)
    }
    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { ctx, size in
                let t = timeline.date.timeIntervalSinceReferenceDate
                for f in flakes {
                    let y = ((f.phase / 6.28) + t * f.speed).truncatingRemainder(dividingBy: 1.1) - 0.05
                    let x = f.x * size.width + sin(t * 0.9 + f.phase) * f.sway
                    let r = f.size
                    ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y * size.height - r, width: r * 2, height: r * 2)),
                             with: .color(.white.opacity(0.85)))
                }
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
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

// 自行绘制的圣诞帽：红色帽身 + 白色帽檐 + 白色绒球，叠在图标右上角。
struct ChristmasHatView: View {
    var size: CGFloat = 30
    var body: some View {
        Canvas { ctx, s in
            let w = s.width, h = s.height
            var hat = Path()
            hat.move(to: CGPoint(x: w * 0.08, y: h * 0.78))
            hat.addQuadCurve(to: CGPoint(x: w * 0.86, y: h * 0.18),
                             control: CGPoint(x: w * 0.30, y: h * 0.30))
            hat.addQuadCurve(to: CGPoint(x: w * 0.92, y: h * 0.78),
                             control: CGPoint(x: w * 0.78, y: h * 0.55))
            hat.closeSubpath()
            ctx.fill(hat, with: .color(Color(red: 0.85, green: 0.10, blue: 0.12)))
            let brim = Path(roundedRect: CGRect(x: w * 0.02, y: h * 0.70, width: w * 0.96, height: h * 0.24),
                            cornerRadius: h * 0.12)
            ctx.fill(brim, with: .color(.white))
            let pom = Path(ellipseIn: CGRect(x: w * 0.72, y: h * 0.02, width: w * 0.28, height: w * 0.28))
            ctx.fill(pom, with: .color(.white))
        }
        .frame(width: size, height: size)
        .rotationEffect(.degrees(18))
        .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
        .allowsHitTesting(false)
    }
}
