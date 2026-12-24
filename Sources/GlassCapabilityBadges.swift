import SwiftUI

/// 保留本地化键，让列表缓存的文字也能响应环境语言变化。
struct GlassCapabilityBadges: View {
    let capabilities: [String]
    let tint: Color

    var body: some View {
        HStack(spacing: 8) {
            ForEach(capabilities, id: \.self) { capability in
                Text(LocalizedStringKey(capability))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(tint).padding(.horizontal, 10).padding(.vertical, 6)
                    .background(tint.opacity(0.07), in: Capsule())
            }
        }
    }
}

// FlowLayout 标签：自动换行
struct FlowTags: View {
    let tags: [String]
    let tint: Color
    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(tags, id: \.self) { tag in
                Text(LocalizedStringKey(tag)).font(.system(size: 10, weight: .medium))
                    .foregroundStyle(tint).padding(.horizontal, 10).padding(.vertical, 6)
                    .background(tint.opacity(0.07), in: Capsule())
            }
        }
    }
}
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
        for v in subviews {
            let sz = v.sizeThatFits(.unspecified)
            if x + sz.width > width { x = 0; y += rowH + spacing; rowH = 0 }
            x += sz.width + spacing; rowH = max(rowH, sz.height)
        }
        return CGSize(width: width, height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let sz = v.sizeThatFits(.unspecified)
            if x + sz.width > bounds.maxX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing; rowH = max(rowH, sz.height)
        }
    }
}
