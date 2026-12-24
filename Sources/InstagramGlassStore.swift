import Foundation
import CoreFoundation
import Darwin

struct InstagramAccount: Identifiable, Sendable {
    let id: String
    var value: Int64?
    var table = ""
    var tableValue: Int64?
    var overrideValue: Int64?
    var canRestore = false
    var error = ""
    var enabled: Bool { value == 1 || value == 2 }
    var readable: Bool { value != nil && error.isEmpty }
    var stateText: String {
        guard readable else { return GL("暂不可读取") }
        return value == 2 ? GL("系统原生样式已开启") : value == 1 ? GL("Instagram 样式已开启") : GL("未开启")
    }
}

struct InstagramSnapshot: Sendable {
    let container: String
    let accounts: [InstagramAccount]
}

struct InstagramGlassStore {
    enum Operation: Sendable { case setEnabled(Bool, style: InstagramGlassStyle = .native), restore }
    static let bundle = "com.burbn.instagram"
    static let group = "group.com.burbn.instagram"
    static let relative = "Documents/mobileconfig"
    let backupRoot: URL
#if INSTAGRAM_GLASS_TESTING
    var fixtureRoot: String?
    var beforeWrite: (() throws -> Void)?
    var failAfterWrite = false
    var metadataReadFailure: Int32?
    var fixtureParent: String?
#endif
    init(backupRoot: URL? = nil) {
        self.backupRoot = backupRoot ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Backups/Instagram")
    }

    func discover() throws -> String {
#if INSTAGRAM_GLASS_TESTING
        if let fixtureParent { return try discover(in: fixtureParent) }
        guard let fixtureRoot else { throw instagramIssue(GL("没有测试目录。")) }
        return fixtureRoot
#else
        let parent = "/private/var/mobile/Containers/Shared/AppGroup"
        return try grant(parent) {
            try discover(in: parent)
        }
#endif
    }

    private func discover(in parent: String) throws -> String {
        let names: [String]
        do { names = try FileManager.default.contentsOfDirectory(atPath: parent) }
        catch { throw instagramIssue(GL("无法列出 AppGroup 共享容器，请检查访问方式。\n") + error.localizedDescription) }
        var candidates: [String] = []
        var errors: [String] = []
        var skipped = 0
        for name in names.sorted() where UUID(uuidString: name) != nil {
            let root = parent + "/" + name
            var info = stat()
            if lstat((root + "/" + Self.relative).cString(using: .utf8)!, &info) != 0 && errno == ENOENT {
                skipped += 1
                continue
            }
            do {
                _ = try safe(root, Self.relative, directory: true)
                try validateIdentity(root)
                candidates.append(root)
            } catch {
                // 保留错误的阶段和系统错误码，避免把权限或格式问题当成目录不存在。
                errors.append(GL("容器 \(name.prefix(8))…，") + error.localizedDescription)
            }
        }
        recordDiscovery(GL("扫描 \(names.count) 项，无配置目录 \(skipped) 项，命中 \(candidates.count) 项。\n") + errors.prefix(8).joined(separator: "\n"))
        guard candidates.count == 1 else {
            if candidates.count > 1 { throw instagramIssue(GL("发现多个通过校验的 Instagram 共享目录，请在连接设置中指定当前目录。")) }
            let detail = errors.isEmpty ? GL("共享容器中没有找到 Documents/mobileconfig。") : errors.prefix(5).joined(separator: "\n")
            throw instagramIssue(GL("未能确认 Instagram 共享目录。\n") + detail)
        }
        return candidates[0]
    }

    private func recordDiscovery(_ text: String) {
#if !INSTAGRAM_GLASS_TESTING
        GlassSandboxRecordDiagnostic(GL("Instagram 目录发现\n") + text)
#endif
    }

    func inspect(container: String) throws -> InstagramSnapshot {
        try access(container) { root in
            let base = try safe(root, Self.relative, directory: true)
            let ids = try FileManager.default.contentsOfDirectory(atPath: base.path)
                .filter { $0.hasSuffix(".data") && numeric(String($0.dropLast(5))) }.sorted()
            guard !ids.isEmpty else { throw instagramIssue(GL("未找到账号配置，请先在 Instagram 登录并打开首页一次。")) }
            let accounts = ids.map { directory -> InstagramAccount in
                let id = String(directory.dropLast(5))
                do {
                    let state = try load(root, id)
                    return InstagramAccount(id: id, value: state.overrides.value ?? state.configuration.value, table: state.name,
                                            tableValue: state.configuration.value, overrideValue: state.overrides.value,
                                            canRestore: (try? baseline(root, id)) != nil)
                } catch { return InstagramAccount(id: id, error: error.localizedDescription) }
            }
            return InstagramSnapshot(container: root, accounts: accounts)
        }
    }

    func change(container: String, account: String, operation: Operation) throws -> String {
        guard numeric(account) else { throw instagramIssue(GL("Instagram 账号标识无效。")) }
        return try access(container) { root in
            let state = try load(root, account)
            let replacement: Data?
            switch operation {
            case .setEnabled(let enabled, let style): replacement = try state.overrides.setting(enabled ? style.rawValue : 0)
            case .restore: replacement = try state.overrides.restoring(baseline(root, account))
            }
            guard replacement != state.overrides.data else { return GL("本地覆盖已是目标状态，无需重复写入。") }
            let originalURL = baselineURL(root, account)
            let hasBaseline = FileManager.default.fileExists(atPath: originalURL.path)
            if hasBaseline { _ = try baseline(root, account) }
            let history = backupRoot.appendingPathComponent("History/\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: history, withIntermediateDirectories: true)
            if let data = state.overrides.data { try data.write(to: history.appendingPathComponent("mc_overrides.json"), options: .atomic) }
            try savePropertyList(["account": account, "container": root, "table": state.name,
                                  "overrideExisted": state.overrides.data != nil], to: history.appendingPathComponent("operation.plist"))
#if INSTAGRAM_GLASS_TESTING
            try beforeWrite?()
#endif
            let current = try load(root, account)
            guard current.name == state.name, current.index == state.index, current.map == state.map,
                  current.configuration.data == state.configuration.data, current.overrides.data == state.overrides.data else {
                throw instagramIssue(GL("Instagram 配置刚刚发生变化，请完全退出 Instagram 后刷新重试。"))
            }
            if !hasBaseline {
                var record: [String: Any] = ["format": 2, "account": account, "existed": state.overrides.data != nil]
                record["data"] = state.overrides.data
                try savePropertyList(record, to: originalURL)
            }
            let relative = Self.relative + "/\(account).data/mc_overrides.json"
            let target = try safe(root, relative, allowMissing: true)
            let attributes = state.overrides.data == nil ? [:] : try FileManager.default.attributesOfItem(atPath: target.path)
            do {
                try writeOverride(replacement, target: target, attributes: attributes)
#if INSTAGRAM_GLASS_TESTING
                if failAfterWrite { throw instagramIssue(GL("模拟回读失败。")) }
#endif
                let verified = try load(root, account)
                guard verified.name == state.name, verified.index == state.index, verified.map == state.map,
                      verified.configuration.data == state.configuration.data, verified.overrides.data == replacement else {
                    throw instagramIssue(GL("Instagram 写后回读不一致。"))
                }
            } catch {
                let cause = error.localizedDescription
                if let current = try? InstagramOverrides(data: readOptional(root, relative)), current.data == replacement {
                    do {
                        try writeOverride(state.overrides.data, target: target, attributes: attributes)
                        guard try readOptional(root, relative) == state.overrides.data else { throw instagramIssue(GL("回滚回读失败。")) }
                    } catch { throw instagramIssue(GL("Instagram 写入失败且回滚未完成，原文件位于 \(history.path)。\(cause)")) }
                }
                throw instagramIssue(GL("Instagram 操作未完成，已保留备份。\(cause)"))
            }
            switch operation {
            case .restore: return GL("已恢复这个账号修改前的本地覆盖，请重新打开 Instagram。")
            case .setEnabled(let enabled, let style): return enabled ? GL("已开启\(style.title)，请重新打开 Instagram。") : GL("已关闭液态玻璃底栏，请重新打开 Instagram。")
            }
        }
    }

    private func writeOverride(_ data: Data?, target: URL, attributes: [FileAttributeKey: Any]) throws {
        if let data {
            try data.write(to: target, options: .atomic)
            try preserveAttributes(attributes, at: target)
        } else if FileManager.default.fileExists(atPath: target.path) {
            try FileManager.default.removeItem(at: target)
        }
    }

    private struct State {
        let name: String
        let index: Data
        let map: Data
        let configuration: InstagramConfiguration
        let overrides: InstagramOverrides
    }
    private func load(_ root: String, _ account: String) throws -> State {
        let table = try loadTable(root, account)
        return State(name: table.name, index: table.index, map: table.map, configuration: table.configuration,
                     overrides: try InstagramOverrides(data: readOptional(root, Self.relative + "/\(account).data/mc_overrides.json")))
    }

    private func loadTable(_ root: String, _ account: String) throws -> State {
        guard numeric(account) else { throw instagramIssue(GL("Instagram 账号标识无效。")) }
        let path = Self.relative + "/\(account).data/"
        let index = try read(root, path + "latest.idx")
        guard let revision = String(data: index, encoding: .utf8), numeric(revision) else {
            throw instagramIssue(GL("Instagram 当前配置表序号无效。"))
        }
        let map = try read(root, path + "params_map.txt")
        let name = revision + ".mctable"
        let config = try InstagramConfiguration(table: read(root, path + name), map: map)
        return State(name: name, index: index, map: map, configuration: config, overrides: try InstagramOverrides(data: nil))
    }
    private func numeric(_ text: String) -> Bool {
        !text.isEmpty && text.count <= 32 && text.utf8.allSatisfy { (48...57).contains($0) }
    }
    private func normalize(_ path: String) throws -> String {
        guard !path.contains("\0"), !path.split(separator: "/").contains(".."), !path.split(separator: "/").contains(".") else {
            throw instagramIssue(GL("Instagram 共享目录路径无效。"))
        }
        var root = (path as NSString).standardizingPath
        if root.hasPrefix("/var/") { root = "/private" + root }
#if INSTAGRAM_GLASS_TESTING
        if let fixtureRoot {
            let fixture = fixtureRoot.hasPrefix("/var/") ? "/private" + fixtureRoot : fixtureRoot
            if root == fixture { return root }
        }
        if let fixtureParent, (root as NSString).deletingLastPathComponent == fixtureParent,
           UUID(uuidString: (root as NSString).lastPathComponent) != nil { return root }
#endif
        let prefix = "/private/var/mobile/Containers/Shared/AppGroup/"
        guard root.hasPrefix(prefix), UUID(uuidString: String(root.dropFirst(prefix.count))) != nil else {
            throw instagramIssue(GL("请填写 Instagram 的共享 AppGroup 容器根目录。"))
        }
        return root
    }
    private func access<T>(_ container: String, _ body: (String) throws -> T) throws -> T {
        let root = try normalize(container)
        // 共享容器需要与发现阶段使用同一父目录授权，单独授权 UUID 目录时系统可能只允许打开目录本身。
        return try grant((root as NSString).deletingLastPathComponent) { try validateIdentity(root); return try body(root) }
    }
    private func grant<T>(_ root: String, _ body: () throws -> T) throws -> T {
#if !INSTAGRAM_GLASS_TESTING
        var diagnostic: NSString?
        let token = WCGrantAccess(root, &diagnostic)
        guard token >= 0 else { throw instagramIssue(GL("无法访问 Instagram 共享目录，请检查连接与签名设置。\n") + (diagnostic as String? ?? "")) }
        defer { WCReleaseAccess(token) }
#endif
        return try body()
    }
    private func validateIdentity(_ root: String) throws {
        // 与 WQ Files 一样先读目录属性。可读且明确属于其他 App 时绝不使用配置兜底。
        var bytes = [UInt8](repeating: 0, count: 512)
        let count = getxattr(root, "com.apple.containermanager.identifier", &bytes, bytes.count, 0, 0)
        if count > 0, let identity = String(bytes: bytes.prefix(count).prefix { $0 != 0 }, encoding: .utf8), !identity.isEmpty {
            guard identity == Self.group else { throw instagramIssue(GL("共享目录标识属于其他应用，未进行修改。")) }
            recordDiscovery(GL("通过目录属性确认 Instagram 共享容器。"))
            return
        }
        let metadata: Data?
        do {
#if INSTAGRAM_GLASS_TESTING
            if let metadataReadFailure { throw NSError(domain: NSPOSIXErrorDomain, code: Int(metadataReadFailure)) }
#endif
            metadata = try readOptional(root, ".com.apple.mobile_container_manager.metadata.plist")
        } catch {
            // root-only 元数据不能决定业务配置是否可读，继续通过 IG 专有映射及主表交叉确认。
            recordDiscovery(GL("系统元数据不可读，尝试 IG 配置校验。") + error.localizedDescription)
            return try validateConfigurationIdentity(root)
        }
        if let metadata {
            guard let plist = try PropertyListSerialization.propertyList(from: metadata, format: nil) as? [String: Any],
                  plist["MCMMetadataIdentifier"] as? String == Self.group else {
                throw instagramIssue(GL("共享目录元数据与 Instagram 不匹配，未进行修改。"))
            }
            recordDiscovery(GL("通过系统元数据确认 Instagram 共享容器。"))
        } else { try validateConfigurationIdentity(root) }
    }

    private func validateConfigurationIdentity(_ root: String) throws {
        let base = try safe(root, Self.relative, directory: true)
        let accounts = try FileManager.default.contentsOfDirectory(atPath: base.path)
            .filter { $0.hasSuffix(".data") && numeric(String($0.dropLast(5))) }.sorted()
        var failures: [String] = []
        for account in accounts {
            do {
                _ = try loadTable(root, String(account.dropLast(5)))
                recordDiscovery(GL("通过 IG 专有映射、实验组及当前主表交叉确认共享容器。"))
                return
            } catch { failures.append(error.localizedDescription) }
        }
        let reason = failures.first ?? GL("没有已登录账号的数字 .data 配置目录。")
        throw instagramIssue(GL("已找到 mobileconfig，但无法通过 Instagram 配置校验。\n") + reason)
    }
    private func safe(_ root: String, _ relative: String, directory: Bool = false, allowMissing: Bool = false) throws -> URL {
        var cursor = root
        let parts = relative.components(separatedBy: "/")
        guard !parts.contains(".."), !parts.contains("."), !parts.contains("") else { throw instagramIssue(GL("Instagram 文件路径无效。")) }
        for (index, part) in ([""] + parts).enumerated() {
            if !part.isEmpty { cursor += "/" + part }
            var info = stat()
            if lstat(cursor, &info) != 0 {
                if allowMissing && index == parts.count && errno == ENOENT { return URL(fileURLWithPath: cursor) }
                throw instagramIssue(GL("无法读取 Instagram 路径 \(part)（系统错误 \(errno)）。"))
            }
            let expected = index == parts.count && !directory ? S_IFREG : S_IFDIR
            guard info.st_mode & S_IFMT == expected else { throw instagramIssue(GL("Instagram 路径包含符号链接或文件类型异常。")) }
        }
        return URL(fileURLWithPath: cursor)
    }
    private func read(_ root: String, _ relative: String) throws -> Data {
        let url = try safe(root, relative)
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else {
            throw instagramIssue(GL("无法打开 Instagram 文件 \(url.lastPathComponent)（系统错误 \(errno)），请检查连接设置。"))
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: 16 * 1024 * 1024 + 1) ?? Data()
        guard !data.isEmpty, data.count <= 16 * 1024 * 1024 else { throw instagramIssue(GL("Instagram 配置为空或过大。")) }
        return data
    }
    private func readOptional(_ root: String, _ relative: String) throws -> Data? {
        let target = try safe(root, relative, allowMissing: true)
        var info = stat()
        if lstat(target.path, &info) != 0 && errno == ENOENT { return nil }
        return try read(root, relative)
    }
    private func baselineURL(_ root: String, _ account: String) -> URL {
        backupRoot.appendingPathComponent("OriginalOverrides/\((root as NSString).lastPathComponent)/\(account).plist")
    }
    private func baseline(_ root: String, _ account: String) throws -> InstagramOverrides {
        let value = try PropertyListSerialization.propertyList(from: Data(contentsOf: baselineURL(root, account)), format: nil) as? [String: Any]
        guard value?["format"] as? Int == 2, value?["account"] as? String == account,
              let existed = value?["existed"] as? Bool else { throw instagramIssue(GL("这个账号没有可用的本地覆盖备份。")) }
        let data = value?["data"] as? Data
        guard existed == (data != nil) else { throw instagramIssue(GL("Instagram 本地覆盖备份不完整。")) }
        return try InstagramOverrides(data: data)
    }
    private func savePropertyList(_ value: [String: Any], to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0).write(to: url, options: .atomic)
    }
    private func preserveAttributes(_ source: [FileAttributeKey: Any], at url: URL) throws {
        var kept: [FileAttributeKey: Any] = [:]
        kept[.posixPermissions] = source[.posixPermissions]
#if os(iOS)
        kept[.protectionKey] = source[.protectionKey]
#endif
        try FileManager.default.setAttributes(kept, ofItemAtPath: url.path)
    }
}
