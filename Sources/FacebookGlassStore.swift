import Foundation
import Darwin

struct FacebookSnapshot: Sendable {
    let container: String
    let enabled: Bool
    let status: String
    let canRestore: Bool
    let accountCount: Int
}

struct FacebookGlassStore {
    enum Operation: Sendable { case setEnabled(Bool), restore }
    static let bundle = "com.facebook.Facebook"
    static let group = "group.com.facebook.Facebook"
    static let relative = "mobileconfig"
    static let overridePath = "mobileconfig/mc_overrides.json"
    let backupRoot: URL
#if FACEBOOK_GLASS_TESTING
    var fixtureRoot: String?
    var fixtureParent: String?
    var metadataReadFailure: Int32?
    var beforeWrite: (() throws -> Void)?
    var failAfterWrite = false
#endif

    init(backupRoot: URL? = nil) {
        self.backupRoot = backupRoot ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Backups/Facebook")
    }

    func discover() throws -> String {
#if FACEBOOK_GLASS_TESTING
        if let fixtureParent { return try discover(in: fixtureParent) }
        guard let fixtureRoot else { throw facebookIssue(GL("没有测试目录。")) }
        return fixtureRoot
#else
        let parent = "/private/var/mobile/Containers/Shared/AppGroup"
        return try grant(parent) { try discover(in: parent) }
#endif
    }

    private func discover(in parent: String) throws -> String {
        let names = try FileManager.default.contentsOfDirectory(atPath: parent)
        var matches: [String] = [], failures: [String] = []
        for name in names.sorted() where UUID(uuidString: name) != nil {
            let root = parent + "/" + name
            var info = stat()
            if lstat(root + "/" + Self.relative, &info) != 0 && errno == ENOENT { continue }
            do {
                _ = try safe(root, Self.relative, directory: true)
                try validateIdentity(root)
                _ = try mapping(root)
                matches.append(root)
            } catch { failures.append(GL("容器 \(name.prefix(8))…，") + error.localizedDescription) }
        }
        recordDiscovery(GL("扫描 \(names.count) 项，命中 \(matches.count) 项。\n") + failures.prefix(5).joined(separator: "\n"))
        guard matches.count == 1 else {
            if matches.count > 1 { throw facebookIssue(GL("发现多个 Facebook 共享目录，请在连接设置中指定当前目录。")) }
            throw facebookIssue(GL("未能确认 Facebook 共享目录，请先登录并打开首页。\n") + failures.prefix(5).joined(separator: "\n"))
        }
        return matches[0]
    }

    private func recordDiscovery(_ text: String) {
#if !FACEBOOK_GLASS_TESTING
        GlassSandboxRecordDiagnostic(GL("Facebook 目录发现\n") + text)
#endif
    }

    func inspect(container: String) throws -> FacebookSnapshot {
        try access(container) { root in
            let state = try load(root)
            return FacebookSnapshot(container: root, enabled: state.overrides.enabled, status: state.overrides.status,
                                    canRestore: (try? baseline(root)) != nil, accountCount: state.mapping.count)
        }
    }

    func change(container: String, operation: Operation) throws -> String {
        try access(container) { root in
            let state = try load(root)
            let replacement: Data?
            switch operation {
            case .setEnabled(let value): replacement = try state.overrides.setting(value)
            case .restore: replacement = try state.overrides.restoring(baseline(root))
            }
            guard replacement != state.overrides.data else { return GL("本地覆盖已是目标状态，无需重复写入。") }
            let originalURL = baselineURL(root)
            let hasBaseline = FileManager.default.fileExists(atPath: originalURL.path)
            if hasBaseline { _ = try baseline(root) }
            let history = backupRoot.appendingPathComponent("History/\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: history, withIntermediateDirectories: true)
            if let data = state.overrides.data { try data.write(to: history.appendingPathComponent("mc_overrides.json"), options: .atomic) }
            try savePropertyList(["container": root, "overrideExisted": state.overrides.data != nil],
                                 to: history.appendingPathComponent("operation.plist"))
#if FACEBOOK_GLASS_TESTING
            try beforeWrite?()
#endif
            let current = try load(root)
            guard current.mapping == state.mapping, current.overrides.data == state.overrides.data else {
                throw facebookIssue(GL("Facebook 配置刚刚发生变化，请完全退出 Facebook 后刷新重试。"))
            }
            if !hasBaseline {
                var record: [String: Any] = ["format": 1, "container": (root as NSString).lastPathComponent,
                                             "existed": state.overrides.data != nil]
                record["data"] = state.overrides.data
                try savePropertyList(record, to: originalURL)
            }
            let target = try safe(root, Self.overridePath, allowMissing: true)
            let attrs = state.overrides.data == nil ? [:] : try FileManager.default.attributesOfItem(atPath: target.path)
            do {
                try writeOverride(replacement, target: target, attributes: attrs)
#if FACEBOOK_GLASS_TESTING
                if failAfterWrite { throw facebookIssue(GL("模拟回读失败。")) }
#endif
                let verified = try load(root)
                guard verified.mapping == state.mapping, verified.overrides.data == replacement else {
                    throw facebookIssue(GL("Facebook 写后回读不一致。"))
                }
            } catch {
                let cause = error.localizedDescription
                if let readback = try? readOptional(root, Self.overridePath), readback == replacement {
                    do {
                        try writeOverride(state.overrides.data, target: target, attributes: attrs)
                        guard try readOptional(root, Self.overridePath) == state.overrides.data else { throw facebookIssue(GL("回滚回读失败。")) }
                    } catch { throw facebookIssue(GL("Facebook 写入失败且回滚未完成，原文件位于 \(history.path)。\(cause)")) }
                } else if replacement == nil, (try? safe(root, Self.overridePath, allowMissing: true)).map({ !FileManager.default.fileExists(atPath: $0.path) }) == true {
                    try writeOverride(state.overrides.data, target: target, attributes: attrs)
                }
                throw facebookIssue(GL("Facebook 操作未完成，已保留备份。\(cause)"))
            }
            switch operation {
            case .setEnabled(let value):
                return value ? GL("已写入系统原生底栏覆盖，请重新打开 Facebook。带 Home 键设备仍受 Facebook 的设备判断限制。") :
                    GL("已写入关闭覆盖，请重新打开 Facebook。")
            case .restore: return GL("已恢复首次操作前的底栏覆盖，其他灰度保持当前值，请重新打开 Facebook。")
            }
        }
    }

    private func writeOverride(_ data: Data?, target: URL, attributes: [FileAttributeKey: Any]) throws {
        if let data {
            try data.write(to: target, options: .atomic)
            try preserveAttributes(attributes, at: target)
        } else if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
    }

    private struct State {
        let mapping: [String: Data]
        let overrides: FacebookOverrides
    }
    private func load(_ root: String) throws -> State {
        State(mapping: try mapping(root), overrides: try FacebookOverrides(data: readOptional(root, Self.overridePath)))
    }

    private func mapping(_ root: String) throws -> [String: Data] {
        let base = try safe(root, Self.relative, directory: true)
        let accounts = try FileManager.default.contentsOfDirectory(atPath: base.path)
            .filter { $0.hasSuffix(".data") && numeric(String($0.dropLast(5))) }.sorted()
        var result: [String: Data] = [:], failures: [String] = []
        for account in accounts {
            let path = Self.relative + "/" + account + "/params_map_kMobileConfigAdminId.txt"
            do {
                guard let data = try readOptional(root, path) else { continue }
                try FacebookMapping.validate(data)
                result[path] = data
            } catch { failures.append(error.localizedDescription) }
        }
        guard !result.isEmpty else {
            throw facebookIssue(GL("没有可校验的 Facebook adminMc 映射，请先打开 Facebook 首页。\n") + failures.prefix(2).joined(separator: "\n"))
        }
        return result
    }

    private func baselineURL(_ root: String) -> URL {
        backupRoot.appendingPathComponent("OriginalOverrides/\((root as NSString).lastPathComponent).plist")
    }
    private func baseline(_ root: String) throws -> FacebookOverrides {
        let value = try PropertyListSerialization.propertyList(from: Data(contentsOf: baselineURL(root)), format: nil) as? [String: Any]
        guard value?["format"] as? Int == 1, value?["container"] as? String == (root as NSString).lastPathComponent,
              let existed = value?["existed"] as? Bool else { throw facebookIssue(GL("没有可用的 Facebook 本地覆盖备份。")) }
        let data = value?["data"] as? Data
        guard existed == (data != nil) else { throw facebookIssue(GL("Facebook 本地覆盖备份不完整。")) }
        return try FacebookOverrides(data: data)
    }

    private func numeric(_ text: String) -> Bool {
        !text.isEmpty && text.count <= 32 && text.utf8.allSatisfy { (48...57).contains($0) }
    }
    private func normalize(_ path: String) throws -> String {
        guard !path.contains("\0"), !path.split(separator: "/").contains(".."), !path.split(separator: "/").contains(".") else {
            throw facebookIssue(GL("Facebook 共享目录路径无效。"))
        }
        var root = (path as NSString).standardizingPath
        if root.hasPrefix("/var/") { root = "/private" + root }
#if FACEBOOK_GLASS_TESTING
        if let fixtureRoot {
            let fixture = fixtureRoot.hasPrefix("/var/") ? "/private" + fixtureRoot : fixtureRoot
            if root == fixture { return root }
        }
        if let fixtureParent, (root as NSString).deletingLastPathComponent == fixtureParent,
           UUID(uuidString: (root as NSString).lastPathComponent) != nil { return root }
#endif
        let prefix = "/private/var/mobile/Containers/Shared/AppGroup/"
        guard root.hasPrefix(prefix), UUID(uuidString: String(root.dropFirst(prefix.count))) != nil else {
            throw facebookIssue(GL("请填写 Facebook 的共享 AppGroup 容器根目录。"))
        }
        return root
    }
    private func access<T>(_ container: String, _ body: (String) throws -> T) throws -> T {
        let root = try normalize(container)
        // 共享容器需要与发现阶段使用同一父目录授权，单独授权 UUID 目录时系统可能只允许打开目录本身。
        return try grant((root as NSString).deletingLastPathComponent) { try validateIdentity(root); return try body(root) }
    }
    private func grant<T>(_ root: String, _ body: () throws -> T) throws -> T {
#if !FACEBOOK_GLASS_TESTING
        var diagnostic: NSString?
        let token = WCGrantAccess(root, &diagnostic)
        guard token >= 0 else { throw facebookIssue(GL("无法访问 Facebook 共享目录，请检查连接与签名设置。\n") + (diagnostic as String? ?? "")) }
        defer { WCReleaseAccess(token) }
#endif
        return try body()
    }
    private func validateIdentity(_ root: String) throws {
        // 与 WQ Files 一样先读目录属性。可读且明确属于其他 App 时绝不使用配置兜底。
        var bytes = [UInt8](repeating: 0, count: 512)
        let count = getxattr(root, "com.apple.containermanager.identifier", &bytes, bytes.count, 0, 0)
        if count > 0, let identity = String(bytes: bytes.prefix(count).prefix { $0 != 0 }, encoding: .utf8), !identity.isEmpty {
            guard identity == Self.group else { throw facebookIssue(GL("共享目录标识属于其他应用，未进行修改。")) }
            recordDiscovery(GL("通过目录属性确认 Facebook 共享容器。"))
            return
        }
        let metadata: Data?
        do {
#if FACEBOOK_GLASS_TESTING
            if let metadataReadFailure { throw NSError(domain: NSPOSIXErrorDomain, code: Int(metadataReadFailure)) }
#endif
            metadata = try readOptional(root, ".com.apple.mobile_container_manager.metadata.plist")
        } catch {
            // root-only 元数据不能决定业务配置是否可读，继续通过 Facebook 专有映射及主表交叉确认。
            recordDiscovery(GL("系统元数据不可读，尝试 Facebook 配置校验。") + error.localizedDescription)
            return try validateConfigurationIdentity(root)
        }
        if let metadata {
            guard let plist = try PropertyListSerialization.propertyList(from: metadata, format: nil) as? [String: Any],
                  plist["MCMMetadataIdentifier"] as? String == Self.group else {
                throw facebookIssue(GL("共享目录元数据与 Facebook 不匹配，未进行修改。"))
            }
            recordDiscovery(GL("通过系统元数据确认 Facebook 共享容器。"))
        } else { try validateConfigurationIdentity(root) }
    }

    private func validateConfigurationIdentity(_ root: String) throws {
        _ = try mapping(root)
        recordDiscovery(GL("通过 Facebook adminMc 映射及底栏参数确认共享容器。"))
    }
    private func safe(_ root: String, _ relative: String, directory: Bool = false, allowMissing: Bool = false) throws -> URL {
        var cursor = root
        let parts = relative.components(separatedBy: "/")
        guard !parts.contains(".."), !parts.contains("."), !parts.contains("") else { throw facebookIssue(GL("Facebook 文件路径无效。")) }
        for (index, part) in ([""] + parts).enumerated() {
            if !part.isEmpty { cursor += "/" + part }
            var info = stat()
            if lstat(cursor, &info) != 0 {
                if allowMissing && index == parts.count && errno == ENOENT { return URL(fileURLWithPath: cursor) }
                throw facebookIssue(GL("无法读取 Facebook 路径 \(part)（系统错误 \(errno)）。"))
            }
            let expected = index == parts.count && !directory ? S_IFREG : S_IFDIR
            guard info.st_mode & S_IFMT == expected else { throw facebookIssue(GL("Facebook 路径包含符号链接或文件类型异常。")) }
        }
        return URL(fileURLWithPath: cursor)
    }
    private func read(_ root: String, _ relative: String) throws -> Data {
        let url = try safe(root, relative)
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else {
            throw facebookIssue(GL("无法打开 Facebook 文件 \(url.lastPathComponent)（系统错误 \(errno)），请检查连接设置。"))
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: 16 * 1024 * 1024 + 1) ?? Data()
        guard !data.isEmpty, data.count <= 16 * 1024 * 1024 else { throw facebookIssue(GL("Facebook 配置为空或过大。")) }
        return data
    }
    private func readOptional(_ root: String, _ relative: String) throws -> Data? {
        let target = try safe(root, relative, allowMissing: true)
        var info = stat()
        if lstat(target.path, &info) != 0 && errno == ENOENT { return nil }
        return try read(root, relative)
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
