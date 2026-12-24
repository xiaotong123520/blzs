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

