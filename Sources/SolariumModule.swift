import Foundation
import SwiftUI
import Combine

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
    private static func withAccess<T>(_ operation: () throws -> T) throws -> T {
        var attempts: [String] = []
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
        // siriactionsd 在连接层就切断，选书签也救不了多开副本。
        let env = GlassSandboxEnvironment()
        let identity = env["hotdogIdentityProblem"] as? String ?? ""
        let isClone = env["isClone"] as? Bool ?? false
        var text = GL("系统 Solarium 开不了：已逐条试过 Preferences 目录、父目录和全局偏好文件本身的授权（worse_query 与 hotd0g），全部拿不到权限。它要写系统偏好目录，这个目录不在 App 容器里，worse_query 给不了 token 是正常的，其它 App 功能不受影响。")
        if isClone {
            text += GL("\n这是多开副本：多开改了 Bundle ID，hotd0g 被系统切断是系统层限制，主包没坏。请用原包（com.ssdsl.qqglasshelper）打开系统 Solarium 开关，开一次全局生效，多开副本里不用再开。")
        }
        if !identity.isEmpty {
            text += "\n" + identity
        } else if !isClone {
            text += GL("\n可行路径：到任一 App 的“连接与签名设置”里，在 hotd0g 本地载体选择“我的 iPhone”下的文件夹（FileProvider 书签），再回来重试；若仍失败，重签时保持原 Bundle ID 与原 App Groups，不要让签名工具改 ID。")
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

    /// 当前三键状态：全部 true 才算已开启。
    static func inspect() throws -> Bool {
        try withAccess {
            let plist = try readPlist()
            return keys.allSatisfy { (plist[$0] as? Bool) == true }
        }
    }

    static var canRestore: Bool { FileManager.default.fileExists(atPath: backupURL.path) }

    static func setEnabled(_ enabled: Bool) throws -> String {
        try withAccess {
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

    var body: some View {
        Form {
            Section {
                Toggle(GL("系统级 Solarium 强开"), isOn: Binding(
                    get: { model.enabled },
                    set: { value in Task { await model.setEnabled(value) } }
                ))
                .disabled(model.busy)
                Text(GL("写入全局偏好三键，跳过 SDK 版本、开发者退出与硬件门控。全局影响所有 App，只对系统标准组件有效，自绘底栏无效。重启或注销后生效。此功能只能靠 hotd0g（worse_query 给不了系统目录权限）；hotd0g 签名不认时需重签保持原 Bundle ID 与原 App Groups。"))
                    .font(.footnote).foregroundStyle(.secondary)
                if (GlassSandboxEnvironment()["isClone"] as? Bool) == true {
                    Text(GL("当前是多开副本：系统开关请用原包打开，开一次全局生效；多开里 hotd0g 被系统切断属正常，主包没坏。"))
                        .font(.footnote).foregroundStyle(.orange)
                }
                Text(GL("三键出处：huami1314/Facet 与 Mikasa-san/Samae（均为 GPL-3.0）逐键一致；本模块为自写实现，未真机验证。开启前自动备份原值，关闭即还原。"))
                    .font(.footnote).foregroundStyle(.secondary)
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
