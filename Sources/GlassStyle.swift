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
    @AppStorage("snowEnabled") private var snowEnabled = true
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
            if snowEnabled && FestivalWindow.isActive(HotUpdateStore.shared.ui) { ChristmasHatView(size: 30).offset(x: 34, y: -34) }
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

