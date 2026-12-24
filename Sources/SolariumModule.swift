import Foundation
import SwiftUI
import Combine
import UIKit
import Darwin

// 系统级 Solarium 强开（2.3.0 新增，自写实现）。
// 三键出处：huami1314/Facet（GPL-3.0）LiquidGlassTool.swift 与
// Mikasa-san/Samae（GPL-3.0）SpringBoard.swift 逐键一致，search-github.md 核实。
// 机制：hotd0g/worse_query 取权后直写全局偏好 plist，备份原值，可还原；
// 跳过 SDK linked-on / 开发者 opt-out / 硬件门控，只对系统标准组件有效，
// 自绘底栏无效，且全局影响所有 App。未真机验证，重启/注销后生效。

enum SolariumStore {
    static let keys = [
        "com.apple.SwiftUI.IgnoreSolariumLinkedOnCheck",
        "com.apple.SwiftUI.IgnoreSolariumOptOut",
        "com.apple.SwiftUI.IgnoreSolariumHardwareCheck"
    ]
    static let preferencesDir = "/var/mobile/Library/Preferences"
    static var plistPath: String { preferencesDir + "/.GlobalPreferences.plist" }

    private static var backupURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Backups/Solarium/original-values.plist")
    }

    private static func issue(_ message: String) -> NSError {
        NSError(domain: "SolariumGlass", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }

    /// 多开副本替代路径：逐个尝试不同授权目标（worse_query 优先、
    /// hotd0g 兜底都在 WCGrantAccess 内），任一能真正读到全局偏好文件
    /// 就用它。全部失败才报人话原因。尝试结果记入访问日志可复制排查。
    private static let grantCandidates = [
        "/var/mobile/Library/Preferences",
        "/private/var/mobile/Library/Preferences",
        "/var/mobile/Library",
        "/private/var/mobile/Library",
        "/var/mobile/Library/Preferences/.GlobalPreferences.plist",
        "/private/var/mobile/Library/Preferences/.GlobalPreferences.plist",
        "/private/var/mobile"
    ]
    // 导入 token 路径（仅消费端，无签发端）：本 App 没有签发/激活/导出
    // token 的功能，任何一份玻璃助手（包括签名正确的那一份）都产生不了
    // token；这里只能消费外部已签发的、覆盖 Library 的 read-write
    // sandbox token。没有现成有效 token 时此路径不可用，不保证多开可用。
    static var importedToken: String {
        get { UserDefaults.standard.string(forKey: "solariumImportedToken") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "solariumImportedToken") }
    }
    private static func consumeImportedToken() -> Int64 {
        let token = importedToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty,
              let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "sandbox_extension_consume") else { return -1 }
        typealias ConsumeFn = @convention(c) (UnsafePointer<CChar>) -> Int64
        let consume = unsafeBitCast(sym, to: ConsumeFn.self)
        return token.withCString { consume($0) }
    }
    private static func releaseToken(_ handle: Int64) {
        guard handle >= 0,
              let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "sandbox_extension_release") else { return }
        typealias ReleaseFn = @convention(c) (Int64) -> Int32
        _ = unsafeBitCast(sym, to: ReleaseFn.self)(handle)
    }

    private static func withAccess<T>(_ operation: () throws -> T) throws -> T {
        var attempts: [String] = []
        let imported = consumeImportedToken()
        if imported >= 0 {
            let readable = (try? Data(contentsOf: URL(fileURLWithPath: plistPath))) != nil
            if readable {
                GlassSandboxRecordDiagnostic(GL("Solarium 授权成功：导入 token"))
                defer { releaseToken(imported) }
                return try operation()
            }
            attempts.append(GL("导入 token：消费成功但读不到全局偏好文件（token 可能不覆盖 Library/Preferences 或已过期；本 App 无签发端，无法自行补发，此路径当前不可用）"))
            releaseToken(imported)
        } else if !importedToken.isEmpty {
            attempts.append(GL("导入 token：消费失败（token 无效或已过期；本 App 无签发端、无法重新激活，需向外部签发方重新获取覆盖 Library/Preferences 的有效 token，否则此路径不可用）"))
        }
        for candidate in grantCandidates {
            var method: NSString?
            let handle = WCGrantAccess(candidate, &method)
            if handle >= 0 {
                // 拿到 token 还要验证真的覆盖目标文件，否则换下一条路径。
                let readable = FileManager.default.isReadableFile(atPath: plistPath)
                    || (try? Data(contentsOf: URL(fileURLWithPath: plistPath))) != nil
                if readable {
                    GlassSandboxRecordDiagnostic(GL("Solarium 授权成功：\(candidate) -> \(method as String? ?? "")"))
                    defer { WCReleaseAccess(handle) }
                    return try operation()
                }
                attempts.append("\(candidate)：拿到 token 但读不到全局偏好文件")
                WCReleaseAccess(handle)
            } else {
                attempts.append("\(candidate)：\(method as String? ?? "grant failed")")
            }
        }
        GlassSandboxRecordDiagnostic(GL("Solarium 全部授权路径失败：\n") + attempts.joined(separator: "\n"))
        // 人话原因：系统偏好目录不在任何 App 容器里，worse_query 给不了
        // token 是正常的（no token 不是 worse_query 坏了）；这条路只能靠
        // hotd0g。FileProvider 书签只是 hotd0g 的载体，签名 ID 对不上时
        // siriactionsd 在连接层就切断，选书签也救不了 ID 不一致。
        let env = GlassSandboxEnvironment()
        let identity = env["hotdogIdentityProblem"] as? String ?? ""
        // isClone 唯一定义在 WCSandbox.h WCIsCloneBundleID：Bundle ID 与
        // 签名 ID 不一致（多开改 ID、或签名工具改了 ID 都算）。
        let isClone = env["isClone"] as? Bool ?? false
        var text = GL("系统 Solarium 开不了：已逐条试过 Preferences 目录、父目录和全局偏好文件本身的授权（worse_query 与 hotd0g），全部拿不到权限。它要写系统偏好目录，这个目录不在 App 容器里，worse_query 给不了 token 是正常的，其它 App 功能不受影响。")
        if isClone {
            text += GL("\n当前 Bundle ID 与签名标识不一致（多开改 ID、或签名工具改了 ID 都会这样），hotd0g 被系统切断是系统层限制，不是功能坏了。要装一份 Bundle ID 与签名标识一致的玻璃助手来开：签名工具里把 Bundle ID 改成签名标识（见本页“签名对齐”），或换与当前 Bundle ID 匹配的描述文件重签；开一次全局生效。")
        }
        if !identity.isEmpty {
            text += "\n" + identity
        } else if !isClone {
            text += GL("\n可行路径：到任一 App 的“连接与签名设置”里，在 hotd0g 本地载体选择“我的 iPhone”下的文件夹（FileProvider 书签），再回来重试；若仍失败，重签时保持当前 Bundle ID 与原 App Groups，不要让签名工具改 ID。")
        }
        text += "\n" + GL("技术细节：") + attempts.joined(separator: "；")
        throw issue(text)
    }

    private static func readPlist() throws -> [String: Any] {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: plistPath)) else { return [:] }
        guard let value = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw issue(GL("全局偏好文件解析失败，未写入。"))
        }
        return value
    }

    private static func writePlist(_ value: [String: Any]) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0)
        try data.write(to: URL(fileURLWithPath: plistPath), options: .atomic)
        let readback = try readPlist()
        for key in keys where (readback[key] as? Bool) != (value[key] as? Bool) {
            throw issue(GL("写入后回读不一致，请用还原恢复原值。"))
        }
    }

    // 替代路径：CFPreferences 全局域。沙盒 App 写 kCFPreferencesAnyApplication
    // 通常被 cfprefsd 拦下或落到自己容器，但值得实测：写后用同一 API 回读，
    // 三键全对才算成功，失败记日志后继续走授权路径，不假报成功。
    private static func cfGlobalValue(_ key: String) -> Bool? {
        let value = CFPreferencesCopyValue(key as CFString, kCFPreferencesAnyApplication,
                                           kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        return (value as? NSNumber)?.boolValue
    }
    private static func tryCFPreferences(enabled: Bool) -> Bool {
        for key in keys {
            CFPreferencesSetValue(key as CFString, enabled ? kCFBooleanTrue : nil,
                                  kCFPreferencesAnyApplication,
                                  kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        }
        let synced = CFPreferencesSynchronize(kCFPreferencesAnyApplication,
                                              kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        let ok = keys.allSatisfy { cfGlobalValue($0) == (enabled ? true : nil) }
        GlassSandboxRecordDiagnostic(GL("Solarium CFPreferences 全局域尝试：同步 \(synced)，回读 \(ok ? "一致" : "不一致")"))
        return ok
    }

    /// 当前三键状态：全部 true 才算已开启。
    static func inspect() throws -> Bool {
        if keys.allSatisfy({ cfGlobalValue($0) == true }) { return true }
        return try withAccess {
            let plist = try readPlist()
            return keys.allSatisfy { (plist[$0] as? Bool) == true }
        }
    }

    static var canRestore: Bool { FileManager.default.fileExists(atPath: backupURL.path) }

    static func setEnabled(_ enabled: Bool) throws -> String {
        if tryCFPreferences(enabled: enabled) {
            return enabled
                ? GL("已通过 CFPreferences 全局域写入 Solarium 强开三键。重启或注销后生效；只对系统标准组件有效。")
                : GL("已通过 CFPreferences 全局域关闭 Solarium 强开。重启或注销后生效。")
        }
        return try withAccess {
            var plist = try readPlist()
            if enabled {
                // 首次开启前备份三键原值（不存在记 NSNull），已有备份不覆盖。
                if !canRestore {
                    var original: [String: Any] = [:]
                    for key in keys { original[key] = plist[key] ?? NSNull() }
                    try FileManager.default.createDirectory(at: backupURL.deletingLastPathComponent(),
                                                            withIntermediateDirectories: true)
                    let data = try PropertyListSerialization.data(fromPropertyList: original, format: .binary, options: 0)
                    try data.write(to: backupURL, options: .withoutOverwriting)
                }
                for key in keys { plist[key] = true }
                try writePlist(plist)
                return GL("已写入 Solarium 强开三键。重启或注销后生效；只对系统标准组件有效，自绘底栏的 App 不受影响。")
            }
            // 关闭即还原：有备份按原值恢复（原不存在的键删除），无备份直接删三键。
            if canRestore,
               let data = try? Data(contentsOf: backupURL),
               let original = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] {
                for key in keys {
                    if let value = original[key], !(value is NSNull) { plist[key] = value }
                    else { plist.removeValue(forKey: key) }
                }
            } else {
                for key in keys { plist.removeValue(forKey: key) }
            }
            try writePlist(plist)
            return GL("已关闭 Solarium 强开并恢复原值。重启或注销后生效。")
        }
    }
}

@MainActor
final class SolariumAppModel: ObservableObject {
    @Published var enabled = false
    @Published var busy = false
    @Published var message = ""
    @Published var error: String?

    func refresh() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            enabled = try await GlassWorker.shared.run { Result(catching: { try SolariumStore.inspect() }) }.get()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func setEnabled(_ value: Bool) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        error = nil
        do {
            message = try await GlassWorker.shared.run { Result(catching: { try SolariumStore.setEnabled(value) }) }.get()
            enabled = value
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct SolariumModuleView: View {
    @ObservedObject var model: SolariumAppModel
    @State private var tokenText = SolariumStore.importedToken

    var body: some View {
        Form {
            Section {
                Toggle(GL("系统级 Solarium 强开"), isOn: Binding(
                    get: { model.enabled },
                    set: { value in Task { await model.setEnabled(value) } }
                ))
                .disabled(model.busy)
                Text(GL("写入全局偏好三键，跳过 SDK 版本、开发者退出与硬件门控。全局影响所有 App，只对系统标准组件有效，自绘底栏无效。重启或注销后生效。此功能只能靠 hotd0g（worse_query 给不了系统目录权限）；hotd0g 签名不认时需重签保持当前 Bundle ID 与原 App Groups。"))
                    .font(.footnote).foregroundStyle(.secondary)
                if (GlassSandboxEnvironment()["isClone"] as? Bool) == true {
                    Text(GL("当前 Bundle ID 与签名标识不一致：系统开关要用两者一致的那一份打开，开一次全局生效；这一份里 hotd0g 被系统切断属正常，不是功能坏了。"))
                        .font(.footnote).foregroundStyle(.orange)
                }
                Text(GL("三键出处：huami1314/Facet 与 Mikasa-san/Samae（均为 GPL-3.0）逐键一致；本模块为自写实现，未真机验证。开启前自动备份原值，关闭即还原。"))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section(GL("签名对齐（多开开不了看这里）")) {
                let env = GlassSandboxEnvironment()
                let installed = env["bundleID"] as? String ?? ""
                let signing = env["signingBundleID"] as? String ?? ""
                // 与横幅/错误文案共用 env 的 isClone，不在此另算一套。
                let isClone = env["isClone"] as? Bool ?? false
                LabeledContent(GL("当前安装 ID"), value: installed)
                LabeledContent(GL("签名标识"), value: signing.isEmpty ? GL("无") : signing)
                if isClone {
                    Text(GL("两个 ID 对不上，系统就切断 hotd0g，系统开关开不了。修法二选一：\n1）签名/多开工具里把玻璃助手的 Bundle ID 改成上面的“签名标识”再签、再装（会变成一个新 App，旧备份先导出；App Groups 保持原样）；\n2）换一张与当前 Bundle ID 匹配的描述文件重签（App Groups 保持原样）。\n装好后打开那一份开系统开关，开一次全局生效，这一份不用再开。选“我的 iPhone”文件夹的书签救不了 ID 对不上。"))
                        .font(.footnote).foregroundStyle(.orange)
                    Button(GL("复制签名标识")) {
                        UIPasteboard.general.string = signing
                    }
                } else if !signing.isEmpty {
                    Text(GL("两个 ID 一致，hotd0g 身份没问题；若仍失败，去“连接与签名设置”选一次“我的 iPhone”文件夹做载体，再重试。"))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            Section(GL("导入 token（仅消费端，无签发端）")) {
                Text(GL("本 App 只有 token 消费端，没有签发、激活或导出 token 的功能——再装一份玻璃助手（哪怕签名正确）也产生不了 token。此入口只能粘贴外部已签发的 token：须由 Bundle ID 与签名标识一致、且本身具备签发能力的正确签名副本/helper 签发，并覆盖 Library/Preferences 的读写权限。没有这样的现成有效 token 时，此路径不可用，不能保证多开能开系统开关；请改用上方“签名对齐”的那一份直接打开。token 只存在本机。"))
                    .font(.footnote).foregroundStyle(.secondary)
                if tokenText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(GL("当前未保存 token：导入路径不可用。"))
                        .font(.footnote).foregroundStyle(.orange)
                }
                TextField(GL("粘贴 token"), text: $tokenText, axis: .vertical)
                    .font(.footnote).autocorrectionDisabled()
                HStack {
                    Button(GL("保存 token")) { SolariumStore.importedToken = tokenText }
                    Spacer()
                    Button(GL("清除"), role: .destructive) {
                        tokenText = ""
                        SolariumStore.importedToken = ""
                    }
                }
            }
            if !model.message.isEmpty {
                Section { Text(model.message).font(.footnote) }
            }
            if let error = model.error {
                Section { Text(error).font(.footnote).foregroundStyle(.red) }
            }
            Section {
                Text(GL("基于 Facet / Samae · GPL-3.0 · 作者 Tong · 微信 CintaLt"))
                    .font(.system(size: 10)).foregroundStyle(.tertiary).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        }
        .navigationTitle(GL("系统 Solarium"))
        .task { await model.refresh() }
    }
}
