import AppKit
import SwiftUI
import Vision

private struct BadgeRenderingFixture: View {
    @ObservedObject var settings: AppLanguageSettings
    var body: some View {
        GlassCapabilityBadges(capabilities: ["自动识别机型", "手动开关"], tint: .black)
            .frame(width: 300, height: 40)
            .scaleEffect(3)
            .frame(width: 1000, height: 180)
            .background(Color.white)
            .environment(\.locale, settings.locale)
    }
}

@main
struct LocalizationRenderingTests {
    @MainActor
    static func main() throws {
        _ = NSApplication.shared
        let defaults = UserDefaults.standard
        let previous = defaults.object(forKey: GlassLocalization.preferenceKey)
        defer {
            if let previous { defaults.set(previous, forKey: GlassLocalization.preferenceKey) }
            else { defaults.removeObject(forKey: GlassLocalization.preferenceKey) }
        }
        let settings = AppLanguageSettings.shared
        settings.select("zh-Hans")
        // 在同一个 NSHostingView 内连续切换语言，覆盖嵌套 ForEach 的缓存行为。
        let view = NSHostingView(rootView: BadgeRenderingFixture(settings: settings))
        view.frame = NSRect(x: 0, y: 0, width: 1000, height: 180)
        let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        var images: [String: Data] = [:]
        for (index, code) in ["zh-Hans", "en", "ja", "ko", "zh-Hant", "en", "zh-Hans"].enumerated() {
            settings.select(code)
            RunLoop.main.run(until: Date().addingTimeInterval(0.25))
            view.layoutSubtreeIfNeeded()
            let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let png = bitmap.representation(using: .png, properties: [:])!
            try png.write(to: output.appendingPathComponent("badges-\(index)-\(code).png"))
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.automaticallyDetectsLanguage = true
            try VNImageRequestHandler(cgImage: bitmap.cgImage!, options: [:]).perform([request])
            let recognized = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " / ")
            if code == "en" {
                precondition(recognized.lowercased().contains("detect device model"), recognized)
                precondition(recognized.lowercased().contains("manual toggle"), recognized)
                precondition(!recognized.contains("自动"), recognized)
            }
            if let first = images[code] { precondition(first == png, "重复切换后的渲染结果不一致：\(code)") }
            else { images[code] = png }
            print("\(code) · \(recognized)")
        }
        precondition(Set(images.values).count == 5, "五种语言的标签渲染没有全部更新")
        print("主机 SwiftUI 连续切换渲染测试通过，未使用模拟器或手机")
        window.contentView = nil
    }
}
