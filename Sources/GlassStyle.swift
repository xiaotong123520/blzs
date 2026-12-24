import SwiftUI

enum GlassStyle {
    static let qqBlue = Color(red: 0.03, green: 0.57, blue: 0.95)
    static let weChatGreen = Color(red: 0.08, green: 0.68, blue: 0.38)
}

struct GlassBackground: View {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    let tint: Color
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color(.systemGroupedBackground)
            LinearGradient(colors: [tint.opacity(scheme == .dark ? 0.16 : 0.12), .clear],
                           startPoint: .topLeading, endPoint: .center)
            Circle().fill(tint.opacity(0.09)).frame(width: 260, height: 260)
                .blur(radius: 65).offset(x: 100, y: -50)
        }.ignoresSafeArea()
    }
}

struct GlassModuleIcon: View {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    let symbol: String
    let tint: Color
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 26).fill(tint.opacity(0.12))
                .frame(width: 92, height: 92).rotationEffect(.degrees(-9))
            RoundedRectangle(cornerRadius: 25).fill(.ultraThinMaterial).frame(width: 82, height: 82)
                .overlay(RoundedRectangle(cornerRadius: 25).stroke(.white.opacity(0.7), lineWidth: 1))
                .shadow(color: tint.opacity(0.12), radius: 18, y: 8)
            Image(systemName: symbol).font(.system(size: 35, weight: .medium)).foregroundStyle(tint.gradient)
        }.accessibilityHidden(true)
    }
}

struct GlassNotice: View {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    let message: String
    let isError: Bool
    var body: some View {
        let color: Color = isError ? .orange : .green
        Label(message, systemImage: isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
            .font(.footnote).foregroundStyle(color).frame(maxWidth: .infinity, alignment: .leading)
            .padding(14).background(color.opacity(0.09), in: RoundedRectangle(cornerRadius: 18))
    }
}

struct ModuleLogSheet: View {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    let title: String
    let log: String
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                Text(log.isEmpty ? GL("还没有操作日志。") : log)
                    .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(20)
            }.navigationTitle(title).navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Button(GL("完成")) { dismiss() } }
                    ToolbarItem(placement: .topBarTrailing) {
                        ShareLink(item: log) { Image(systemName: "square.and.arrow.up") }
                            .accessibilityLabel(GL("导出日志"))
                    }
                }
        }
    }
}

// MARK: - 网易云深色通透 Liquid Glass（Tong 推荐表整合）
// iOS 26+ 直接 .glassEffect()；兼容低版本回退 .ultraThinMaterial + 白色边缘高光。
// 第三方 LiquidGlass(Metal) 未引入：未验证许可证与可编译性，引入有弄挂构建风险，
// 原生 glassEffect 已覆盖需求，故不加未验证依赖。
extension View {
    @ViewBuilder
    func neteaseGlass(cornerRadius: CGFloat = 20, interactive: Bool = false) -> some View {
        if #available(iOS 26.0, *) {
            if interactive {
                glassEffect(.regular.interactive(), in: .rect(cornerRadius: cornerRadius))
            } else {
                glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
            }
        } else {
            background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius))
                .overlay(RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.08)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
        }
    }

    /// 网易云深色通透感：深色背景 + .ultraThinMaterial + 白色边缘高光。
    /// iOS 26+ 叠加原生 glassEffect，低版本纯材质回退。
    @ViewBuilder
    func neteaseDarkGlass(cornerRadius: CGFloat = 20) -> some View {
        let base = background(
            ZStack {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(LinearGradient(colors: [Color(red: 0.08, green: 0.08, blue: 0.12),
                                                  Color(red: 0.16, green: 0.10, blue: 0.14)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                RoundedRectangle(cornerRadius: cornerRadius).fill(.ultraThinMaterial).opacity(0.55)
            })
            .overlay(RoundedRectangle(cornerRadius: cornerRadius)
                .stroke(LinearGradient(colors: [.white.opacity(0.65), .white.opacity(0.10)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        if #available(iOS 26.0, *) {
            base.glassEffect(.regular.interactive(), in: .rect(cornerRadius: cornerRadius))
        } else {
            base
        }
    }
}
