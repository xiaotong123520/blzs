import Foundation
import Darwin

struct BiliSnapshot: Sendable {
    let container: String
    let enabled: Bool
    let flagEnabled: Bool
    let modelAllowed: Bool
    let version: String
    let pinned: Bool
    let canRestore: Bool
}

// 与 QQ 共用发现和授权接口；由 GlassWorker 串行调用。
struct BiliGlassStore {
    enum Operation: Sendable { case setEnabled(Bool), restore }
    let backupRoot: URL
    static let relativePath = "Library/Preferences/dd_core_data.plist"
    static let bundles = ["tv.danmaku.bilianime", "com.bilibili.inter"]
#if BILI_GLASS_TESTING
    var fixtureRoot: String?
    var beforeWrite: (() throws -> Void)?
    var testWriter: ((Data, URL) throws -> Void)?
    var discoveryPath: String?
#endif

    init(backupRoot: URL? = nil) {
        self.backupRoot = backupRoot ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Backups/Bili", isDirectory: true)
    }

    private func issue(_ message: String) -> NSError {
        NSError(domain: "BiliGlass", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }

    func discover(bundle: String) throws -> (String, String) {
        guard Self.bundles.contains(bundle) else { throw issue(GL("不支持的 B 站版本标识。")) }
#if BILI_GLASS_TESTING
        guard let path = fixtureRoot else { throw issue(GL("未设置测试目录。")) }
        return (try normalize(discoveryPath ?? path), GL("使用离线测试目录"))
#else
        var diagnostic: NSString?
        guard let path = GlassDataContainerForBundleIdentifier(bundle, &diagnostic) else {
            throw issue(GL("未找到对应 B 站的数据目录，请先安装并打开一次。\n") + (diagnostic as String? ?? ""))
        }
        return (try normalize(path), diagnostic as String? ?? "")
#endif
    }

    func resolve(bundle: String, model: String, preferredContainer: String? = nil) throws -> (BiliSnapshot, String) {
        var diagnostic = ""
        if let preferredContainer, !preferredContainer.isEmpty {
            do {
                let state = try inspect(container: preferredContainer, bundle: bundle, model: model)
                return (state, GL("已复查并复用 B 站数据目录：") + state.container)
            } catch { diagnostic = GL("上次目录复查失败，重新定位：") + error.localizedDescription + "\n" }
        }
        let discovery = try discover(bundle: bundle)
        let state = try inspect(container: discovery.0, bundle: bundle, model: model)
        return (state, diagnostic + discovery.1)
    }

    func inspect(container: String, bundle: String, model: String) throws -> BiliSnapshot {
        try withAccess(container: container, bundle: bundle) { root, target in
            let config = try BiliConfiguration(read(target))
            let allowed = config.devices.contains(model)
            let saved = try baseline(root: root, bundle: bundle)
            return BiliSnapshot(container: root, enabled: config.enabled && allowed,
                                flagEnabled: config.enabled, modelAllowed: allowed, version: config.version,
                                pinned: config.pinned, canRestore: saved != nil)
        }
    }

    func change(container: String, bundle: String, model: String, operation: Operation) throws -> String {
        try withAccess(container: container, bundle: bundle) { root, target in
            let original = try read(target)
            let current = try BiliConfiguration(original)
            let saved = try baseline(root: root, bundle: bundle)
            let output: Data
            switch operation {
            case .setEnabled(let enabled): output = try current.settingEnabled(enabled, for: model, baseline: saved)
            case .restore:
                guard let saved else { throw issue(GL("当前安装还没有可恢复的原始设置。")) }
                output = try current.restoring(saved)
            }
            let directory = backupDirectory(root: root, bundle: bundle)
            if saved == nil {
                let record: [String: Any] = ["container": root, "bundle": bundle, "data": original]
                let data = try PropertyListSerialization.data(fromPropertyList: record, format: .binary, options: 0)
                try saveBackup(data, at: directory.appendingPathComponent("OriginalSettings.plist"))
            }
            // 每次操作保存完整源文件，首次基线始终不覆盖。
            let transaction = directory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try saveBackup(original, at: transaction.appendingPathComponent("dd_core_data.plist"))
            let journalURL = transaction.appendingPathComponent("Transaction.plist")
            var journal: [String: Any] = ["container": root, "bundle": bundle, "path": Self.relativePath,
                                         "date": Date(), "pending": true]
            func saveJournal() throws {
                let data = try PropertyListSerialization.data(fromPropertyList: journal, format: .binary, options: 0)
                try data.write(to: journalURL, options: .atomic)
                guard try Data(contentsOf: journalURL) == data else { throw issue(GL("事务记录回读失败。")) }
            }
            try saveJournal()
#if BILI_GLASS_TESTING
            try beforeWrite?()
#endif
            try safePath(root: root, target: target)
            guard try read(target) == original else { throw issue(GL("B 站配置在读取后发生变化，请完全退出 B 站后重试。")) }
            if output != original {
                let attributes = try FileManager.default.attributesOfItem(atPath: target.path)
                do {
                    try write(output, to: target, attributes: attributes)
                    let readback = try read(target)
                    guard readback == output else { throw issue(GL("写入后的配置回读不一致。")) }
                    _ = try BiliConfiguration(readback)
                } catch {
                    let failure = error.localizedDescription
                    do {
                        try safePath(root: root, target: target)
                        try write(original, to: target, attributes: attributes)
                        guard try read(target) == original else { throw issue(GL("回滚回读不一致。")) }
                    } catch {
                        throw issue(failure + GL("。回滚未完成，原文件保存在：") + transaction.path)
                    }
                    journal["pending"] = false
                    journal["rolledBack"] = true
                    try? saveJournal()
                    throw issue(failure + GL("。已恢复本次操作前的文件。"))
                }
            }
            journal["pending"] = false
            do { try saveJournal() }
            catch { return GL("配置已写入并通过回读校验；事务完成记录未保存，备份位于：") + transaction.path }
            switch operation {
            case .restore: return GL("已恢复当前安装的原始设置，请重新打开 B 站。")
            case .setEnabled(let enabled): return enabled ? GL("两项灰度配置已写入并通过回读校验，请重新打开 B 站。") : GL("已关闭自适应底栏，请重新打开 B 站。")
            }
        }
    }

    private func normalize(_ path: String) throws -> String {
        guard !path.split(separator: "/").contains(".."), !path.contains("\0") else { throw issue(GL("B 站数据目录包含非法路径。")) }
        var root = (path as NSString).standardizingPath
        if root.hasPrefix("/private/var/") { root.removeFirst(8) }
        var own = (NSHomeDirectory() as NSString).standardizingPath
        if own.hasPrefix("/private/var/") { own.removeFirst(8) }
        guard root != own else { throw issue(GL("检测结果指向玻璃助手自身目录，已拒绝读写并停止操作。")) }
#if BILI_GLASS_TESTING
        if let fixtureRoot, root == (fixtureRoot as NSString).standardizingPath { return root }
#endif
        let prefix = "/var/mobile/Containers/Data/Application/"
        guard root.hasPrefix(prefix), let uuid = UUID(uuidString: String(root.dropFirst(prefix.count))) else {
            throw issue(GL("B 站数据目录无效，请重新定位。"))
        }
        return prefix + uuid.uuidString
    }

    private func safePath(root: String, target: URL) throws {
        guard target.path.hasPrefix(root + "/") else { throw issue(GL("目标文件不在 B 站数据目录内。")) }
        let relative = String(target.path.dropFirst(root.count + 1))
        var cursor = root
        for part in [""] + relative.components(separatedBy: "/") {
            if !part.isEmpty { cursor += "/" + part }
            var info = stat()
            guard lstat(cursor, &info) == 0 else { throw issue(GL("无法读取 B 站配置路径：") + cursor) }
            let type = info.st_mode & S_IFMT
            guard type == (cursor == target.path ? S_IFREG : S_IFDIR) else {
                throw issue(GL("B 站配置路径含符号链接或非普通文件，已停止操作。"))
            }
        }
    }

    private func withAccess<T>(container: String, bundle: String, operation: (String, URL) throws -> T) throws -> T {
        guard Self.bundles.contains(bundle) else { throw issue(GL("不支持的 B 站版本标识。")) }
        let root = try normalize(container)
#if !BILI_GLASS_TESTING
        var method: NSString?
        let handle = WCGrantAccess(root, &method)
        guard handle >= 0 else { throw issue(GL("无法访问 B 站数据目录，请检查连接与签名设置。\n") + (method as String? ?? "")) }
        defer { WCReleaseAccess(handle) }
#endif
        let target = URL(fileURLWithPath: root).appendingPathComponent(Self.relativePath)
        try safePath(root: root, target: target)
        let metadata = URL(fileURLWithPath: root).appendingPathComponent(".com.apple.mobile_container_manager.metadata.plist")
        if FileManager.default.fileExists(atPath: metadata.path) {
            try safePath(root: root, target: metadata)
            // 系统元数据可能由系统独占。可读时辅助校验，不把它的权限当成业务文件权限。
            if let data = try readMetadataIfPermitted(metadata) {
                let value = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
                guard value?["MCMMetadataIdentifier"] as? String == bundle else { throw issue(GL("数据目录属于其他应用，请重新定位对应的 B 站版本。")) }
            }
        }
        return try operation(root, target)
    }

    private func read(_ url: URL) throws -> Data {
        let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else {
            let code = errno
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [
                NSLocalizedDescriptionKey: GL("无法读取 B 站配置 \(url.lastPathComponent)（系统错误 \(code)），请检查访问通道。"),
                NSFilePathErrorKey: url.path])
        }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? file.close() }
        let data = try file.read(upToCount: 32 * 1024 * 1024 + 1) ?? Data()
        guard !data.isEmpty, data.count <= 32 * 1024 * 1024 else { throw issue(GL("配置为空或超过大小限制，未修改文件。")) }
        return data
    }

    private func readMetadataIfPermitted(_ url: URL) throws -> Data? {
        // 使用只读打开，避免 Foundation 对系统文件的权限错误产生“保存文件”的误导提示。
        let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else {
            let code = errno
            if code == EPERM || code == EACCES || code == ENOENT { return nil }
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [NSFilePathErrorKey: url.path])
        }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? file.close() }
        let data = try file.read(upToCount: 256 * 1024 + 1) ?? Data()
        guard !data.isEmpty, data.count <= 256 * 1024 else { throw issue(GL("数据目录元数据结构异常，已停止操作。")) }
        return data
    }

    private func backupDirectory(root: String, bundle: String) -> URL {
        backupRoot.appendingPathComponent(bundle, isDirectory: true)
            .appendingPathComponent(URL(fileURLWithPath: root).lastPathComponent, isDirectory: true)
    }

    private func baseline(root: String, bundle: String) throws -> BiliConfiguration? {
        let url = backupDirectory(root: root, bundle: bundle).appendingPathComponent("OriginalSettings.plist")
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard let record = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any],
              record["container"] as? String == root, record["bundle"] as? String == bundle,
              let data = record["data"] as? Data else { throw issue(GL("原始设置与当前安装目录不匹配，未修改文件。")) }
        return try BiliConfiguration(data)
    }

    private func saveBackup(_ data: Data, at url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .withoutOverwriting)
        guard try Data(contentsOf: url) == data else { throw issue(GL("备份回读失败，未修改目标文件。")) }
    }

    private func write(_ data: Data, to url: URL, attributes: [FileAttributeKey: Any]) throws {
#if BILI_GLASS_TESTING
        if let testWriter { try testWriter(data, url); return }
#endif
        try data.write(to: url, options: .atomic)
        var keep: [FileAttributeKey: Any] = [.posixPermissions: attributes[.posixPermissions] ?? 0o600]
#if os(iOS)
        keep[.protectionKey] = attributes[.protectionKey]
#endif
        try FileManager.default.setAttributes(keep, ofItemAtPath: url.path)
    }
}
