import SwiftUI

struct GlassFeatureHero: View {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    let icon: String
    let title: String
    let subtitle: String
    let tint: Color
    let tags: [String]
    let items: [(String, String)]
    // 无包内 asset 的 App（如 Messenger）传 bundleID，按 iconURLs/iTunes Lookup 在线拉真图标。
    var bundleID: String? = nil
    var placeholderSymbol: String = "bubble.left.and.bubble.right.fill"
    var body: some View {
        VStack(spacing: 14) {
            if let bundleID {
                RemoteAppIcon(bundleID: bundleID, size: 82, placeholderSymbol: placeholderSymbol, tint: tint)
                    .shadow(color: tint.opacity(0.12), radius: 18, y: 8)
            } else if icon.isEmpty {
                Image(systemName: placeholderSymbol).font(.system(size: 45)).foregroundStyle(tint)
                    .frame(width: 82, height: 82).background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 20))
            } else { NativeAppIcon(name: icon, size: 82).shadow(color: tint.opacity(0.12), radius: 18, y: 8) }
            VStack(spacing: 6) {
                Text(title).font(.system(size: 29, weight: .bold, design: .rounded))
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                ForEach(tags, id: \.self) { tag in
                    Label(tag, systemImage: "checkmark.seal")
                        .font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                        .padding(.horizontal, 9).padding(.vertical, 6).background(.thinMaterial, in: Capsule())
                }.id(languageSettings.locale.identifier)
            }
            HStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    VStack(spacing: 4) {
                        Image(systemName: item.1).font(.system(size: 21, weight: .medium))
                        Text(item.0).font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(index == 0 ? tint : Color.primary.opacity(0.8))
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                    .background(index == 0 ? tint.opacity(0.1) : .clear, in: Capsule())
                }.id(languageSettings.locale.identifier)
            }
            .padding(6).frame(maxWidth: 330)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(.white.opacity(0.75), lineWidth: 1))
            .shadow(color: tint.opacity(0.09), radius: 18, y: 8)
            .padding(.top, 2).accessibilityLabel(GL("液态玻璃底栏示意"))
        }.frame(maxWidth: .infinity).padding(.vertical, 16)
    }
}

struct GlassFeatureHeading: View {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    let title: String
    let subtitle: String
    let symbol: String
    let tint: Color
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }.padding(.bottom, 5)
    }
}

struct GlassFeatureStatus: View {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    let title: String
    let detail: String
    let ready: Bool
    let tint: Color
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: ready ? "checkmark.circle.fill" : "circle.dashed")
                .font(.system(size: 31)).foregroundStyle(ready ? .green : tint)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }.padding(.vertical, 8)
    }
}
