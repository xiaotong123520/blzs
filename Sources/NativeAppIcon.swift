import SwiftUI

// 使用安装包内的原生图标，统一入口和详情页的外观。
struct NativeAppIcon: View {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    let name: String
    var size: CGFloat = 62
    var body: some View {
        Image(name).resizable().scaledToFit()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.23, style: .continuous))
            .accessibilityHidden(true)
    }
}
