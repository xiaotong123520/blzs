import Foundation
import Darwin

// 实验键探测的数据层：只读扫描目标容器里浅层的 plist/JSON，找键名命中关键词的条目；
// 用户点选后才备份并翻转布尔 / "true"/"false" 字符串，未命中绝不写入猜测键。
// 容器定位与授权复用基底接口（Bridge.h 已导入 Upstream/WCSandbox.h）：
//   GlassDataContainerForBundleIdentifier(bundle, &diagnostic) -> String?
//   WCGrantAccess(path, &method) -> Int64（>=0 成功）/ WCReleaseAccess(handle)
// 调用方须经 GlassWorker 串行执行，与其他模块一致。

/// 键路径的一段：字典键或数组下标。
enum ProbeKeyComponent: Equatable, Sendable {
    case key(String)
    case index(Int)

    var display: String {
        switch self {
        case .key(let name): return name
        case .index(let index): return "[\(index)]"
        }
    }
}

/// 命中条目的当前值类型。只有布尔与 "true"/"false" 字符串可翻转写入，其余只展示。
enum ProbeValueKind: String, Sendable {
    case bool
    case stringBool
    case number
    case string
    case array
    case dictionary
    case data
    case date
    case null
    case other

    var label: String {
        switch self {
        case .bool: return GL("布尔")
        case .stringBool: return GL("字符串布尔")
        case .number: return GL("数字")
        case .string: return GL("字符串")
        case .array: return GL("数组")
        case .dictionary: return GL("字典")
        case .data: return GL("数据")
        case .date: return GL("日期")
        case .null: return GL("空值")
        case .other: return GL("其他")
        }
    }

    var isWritable: Bool { self == .bool || self == .stringBool }
}

/// 一条扫描命中：文件（相对容器根）、键路径、当前值类型与预览。
struct ProbeHit: Identifiable, Equatable, Sendable {
    let relativePath: String
    let keyPath: [ProbeKeyComponent]
    let kind: ProbeValueKind
    let preview: String
    /// kind 为 bool / stringBool 时的当前布尔值，其余为 nil。
    let boolValue: Bool?
    /// 2.3.0 深度探测：命中位于字符串化 JSON 内部时，keyPath 指向外层字符串键，
    /// innerKeyPath 是内层 JSON 的键路径；普通命中为空。MMKV/SQLite 原始字节命中
    /// kind=.other、只展示不写入（改字节会破坏校验/索引）。
    var innerKeyPath: [ProbeKeyComponent] = []

    var id: String { relativePath + "\u{1}" + displayKeyPath }
    var displayKeyPath: String {
        var text = ""
        for component in keyPath {
            switch component {
            case .key(let name): text += text.isEmpty ? name : "." + name
            case .index(let index): text += "[\(index)]"
            }
        }
        if !innerKeyPath.isEmpty {
            var inner = ""
            for component in innerKeyPath {
                switch component {
                case .key(let name): inner += inner.isEmpty ? name : "." + name
                case .index(let index): inner += "[\(index)]"
                }
            }
            text += " › " + inner
        }
        return text
    }
    var isWritable: Bool { kind.isWritable && boolValue != nil }
}

struct ProbeScanResult: Sendable {
    let container: String
    let hits: [ProbeHit]
    let filesScanned: Int
    /// 因超大小上限跳过的 plist/JSON 数。
    let filesSkipped: Int
    /// 解析失败的 plist/JSON 数（加密/私有格式等，只计数不报错）。
    let parseFailures: Int
    /// 是否因文件数或命中数上限截断。
    let truncated: Bool
}

/// 最近一次可还原备份的摘要（读本 App Documents，不需要目标容器授权）。
struct ProbeBackupInfo: Equatable, Sendable {
    let directoryName: String
    let date: Date?
    let relativePath: String
    let summary: String
}

/// 自定义键写入的值。类型与已有值不匹配时拒绝写入，不做隐式转换。
enum ProbeCustomValue: Sendable {
    case bool(Bool)
    case string(String)
    case number(Double)

    var foundationValue: Any {
        switch self {
        case .bool(let value): return value
        case .string(let value): return value
        case .number(let value): return NSNumber(value: value)
        }
    }

    var display: String {
        switch self {
        case .bool(let value): return value ? "true" : "false"
        case .string(let value): return value
        case .number(let value): return NSNumber(value: value).stringValue
        }
    }
}

struct ProbeStore {
    /// 本 App Documents/Backups/Probe/，其下按 <bundle>/<时间戳>/ 存备份。
    let backupRoot: URL

    // 扫描上限：浅层、小文件、限量，避免遍历重型目录拖死或误读大文件。
    static let scanFileSizeLimit = 2 * 1024 * 1024
    /// MMKV/SQLite 原始字节扫描的单文件上限。
    static let rawScanFileSizeLimit = 16 * 1024 * 1024
    static let writeFileSizeLimit = 8 * 1024 * 1024
    static let scanFileCountLimit = 400
    static let hitCountLimit = 500
    static let nodeCountLimitPerFile = 20_000
    static let valueDepthLimit = 12
    /// Library/Preferences 下最多深入 2 层（含顶层 *.plist）。
    static let preferencesDepthLimit = 2
    /// Documents 下最多深入 3 层。
    static let documentsDepthLimit = 3

    /// 键名关键词（小写包含匹配）：任务给定 8 个 + research-apps.md 探测设计补的 tab_bar / ios26 / ios27。
    static let keywords = ["liquid", "glass", "solarium", "foldable", "duo",
                           "redesign", "adaptive_layout", "tabbar", "tab_bar", "ios26", "ios27"]

    /// 跳过的重型目录名（小写精确匹配）。
    private static let heavyDirectories: Set<String> = [
        "caches", "cache", "tmp", "temp", "logs", "log", "media", "videos", "video",
        "images", "image", "photos", "downloads", "download", "audio", "music", "movies"
    ]

    init(backupRoot: URL? = nil) {
        self.backupRoot = backupRoot ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Backups/Probe", isDirectory: true)
    }

    private func issue(_ message: String) -> NSError {
        NSError(domain: "ProbeGlass", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }

    // MARK: - 容器定位与授权

    private func bundleID(of app: ProbeApp) throws -> String {
        guard let bundle = app.bundleID, !bundle.isEmpty else {
            throw issue(GL("\(app.name) 的 Bundle ID 待核实，核实前不扫描、不写入。"))
        }
        return bundle
    }

    /// 经基底 SandboxAccess（worse_query / hotd0g）定位目标数据容器。
    func resolveContainer(app: ProbeApp) throws -> String {
        let bundle = try bundleID(of: app)
        var diagnostic: NSString?
        guard let path = GlassDataContainerForBundleIdentifier(bundle, &diagnostic) else {
            throw issue(GL("未找到 \(app.name) 的数据目录，请先安装并打开一次。\n") + (diagnostic as String? ?? ""))
        }
        return try normalize(path, app: app)
    }

    private func normalize(_ path: String, app: ProbeApp) throws -> String {
        guard !path.split(separator: "/").contains(".."), !path.contains("\0") else {
            throw issue(GL("\(app.name) 数据目录包含非法路径。"))
        }
        var root = (path as NSString).standardizingPath
        if root.hasPrefix("/private/var/") { root.removeFirst(8) }
        var own = (NSHomeDirectory() as NSString).standardizingPath
        if own.hasPrefix("/private/var/") { own.removeFirst(8) }
        guard root != own else { throw issue(GL("检测结果指向玻璃助手自身目录，已拒绝读写并停止操作。")) }
        let prefix = "/var/mobile/Containers/Data/Application/"
        guard root.hasPrefix(prefix), let uuid = UUID(uuidString: String(root.dropFirst(prefix.count))) else {
            throw issue(GL("\(app.name) 数据目录无效，请重新定位。"))
        }
        return prefix + uuid.uuidString
    }

    /// 申请沙盒扩展后执行操作；并在元数据可读时校验容器确实属于目标 Bundle ID
    /// （对「常识待核」的 Bundle ID 尤其重要：标识对不上就停，不写错 App）。
    private func withAccess<T>(app: ProbeApp, container: String, operation: (String) throws -> T) throws -> T {
        let bundle = try bundleID(of: app)
        let root = try normalize(container, app: app)
        var method: NSString?
        let handle = WCGrantAccess(root, &method)
        guard handle >= 0 else {
            throw issue(GL("无法访问 \(app.name) 数据目录，请检查连接与签名设置。\n") + (method as String? ?? ""))
        }
        defer { WCReleaseAccess(handle) }
        let metadataRelative = ".com.apple.mobile_container_manager.metadata.plist"
        let metadata = URL(fileURLWithPath: root).appendingPathComponent(metadataRelative)
        if FileManager.default.fileExists(atPath: metadata.path),
           let data = try readIfPermitted(metadata, limit: 256 * 1024),
           let value = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
           let identifier = value["MCMMetadataIdentifier"] as? String {
            guard identifier == bundle else {
                throw issue(GL("数据目录属于其他应用（\(identifier)），已停止操作，请核对 Bundle ID。"))
            }
        }
        return try operation(root)
    }

    /// 校验相对路径本身安全：无绝对路径、无 ..、无空段、无 NUL。
    private func validateRelativePath(_ relativePath: String) throws -> [String] {
        let trimmed = relativePath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("/"), !trimmed.contains("\0"),
              !trimmed.contains("\\") else {
            throw issue(GL("相对路径不合法：\(relativePath)"))
        }
        let parts = trimmed.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
            throw issue(GL("相对路径不合法：\(relativePath)"))
        }
        return parts
    }

    /// 逐段 lstat 校验容器内路径：中间段必须是真实目录，叶子按要求是普通文件；
    /// 任一段是符号链接即拒绝，防止写穿到容器外。
    private func safePath(root: String, relativePath: String, leafMustExist: Bool) throws -> URL {
        let parts = try validateRelativePath(relativePath)
        var cursor = root
        for (index, part) in parts.enumerated() {
            cursor += "/" + part
            let isLeaf = index == parts.count - 1
            var info = stat()
            if lstat(cursor, &info) != 0 {
                if isLeaf && !leafMustExist { continue }
                throw issue(GL("无法读取目标路径：\(relativePath)"))
            }
            let type = info.st_mode & S_IFMT
            let expected = isLeaf ? S_IFREG : S_IFDIR
            guard type == expected else {
                throw issue(GL("目标路径含符号链接或非普通文件，已停止操作：\(relativePath)"))
            }
        }
        return URL(fileURLWithPath: root).appendingPathComponent(parts.joined(separator: "/"))
    }

    private func readFile(_ url: URL, limit: Int) throws -> Data {
        let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else {
            let code = errno
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [
                NSLocalizedDescriptionKey: GL("无法读取 \(url.lastPathComponent)（系统错误 \(code)），请检查访问通道。"),
                NSFilePathErrorKey: url.path])
        }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? file.close() }
        let data = try file.read(upToCount: limit + 1) ?? Data()
        guard data.count <= limit else { throw issue(GL("文件超过大小限制，未修改：\(url.lastPathComponent)")) }
        return data
    }

    /// 元数据专用：权限不足时返回 nil，不把系统文件的权限当成业务文件权限。
    private func readIfPermitted(_ url: URL, limit: Int) throws -> Data? {
        let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else {
            let code = errno
            if code == EPERM || code == EACCES || code == ENOENT { return nil }
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [NSFilePathErrorKey: url.path])
        }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? file.close() }
        let data = try file.read(upToCount: limit + 1) ?? Data()
        guard !data.isEmpty, data.count <= limit else { return nil }
        return data
    }

    // MARK: - 只读扫描

    func scan(app: ProbeApp) throws -> ProbeScanResult {
        let container = try resolveContainer(app: app)
        return try withAccess(app: app, container: container) { root in
            var files: [String] = []
            var skipped = 0
            var truncated = false
            collectFiles(root: root, relativeDir: "Library/Preferences",
                         depth: 1, maxDepth: Self.preferencesDepthLimit,
                         files: &files, skipped: &skipped, truncated: &truncated)
            collectFiles(root: root, relativeDir: "Documents",
                         depth: 1, maxDepth: Self.documentsDepthLimit,
                         files: &files, skipped: &skipped, truncated: &truncated)
            collectFiles(root: root, relativeDir: "Library/Application Support",
                         depth: 1, maxDepth: Self.documentsDepthLimit,
                         files: &files, skipped: &skipped, truncated: &truncated)

            var hits: [ProbeHit] = []
            var parseFailures = 0
            var scanned = 0
            for relativePath in files {
                if hits.count >= Self.hitCountLimit { truncated = true; break }
                guard let url = try? safePath(root: root, relativePath: relativePath, leafMustExist: true),
                      let data = try? readFile(url, limit: Self.scanFileSizeLimit) else {
                    skipped += 1
                    continue
                }
                scanned += 1
                guard let parsed = try? parse(data: data, relativePath: relativePath) else {
                    parseFailures += 1
                    continue
                }
                var budget = Self.nodeCountLimitPerFile
                collectHits(value: parsed.root, relativePath: relativePath, keyPath: [],
                            depth: 0, budget: &budget, hits: &hits)
            }
            // 2.3.0 深度探测（自写，机制参照 QQ MMKV / TikTok SQLite 已验证存储）：
            // MMKV 与 SQLite 只做原始字节只读扫描，命中只展示位置与上下文，不写入。
            var rawFiles: [String] = []
            collectRawFiles(root: root, relativeDir: "Documents", depth: 1, maxDepth: 4, files: &rawFiles)
            collectRawFiles(root: root, relativeDir: "Library", depth: 1, maxDepth: 3, files: &rawFiles)
            for relativePath in rawFiles {
                if hits.count >= Self.hitCountLimit { truncated = true; break }
                guard let url = try? safePath(root: root, relativePath: relativePath, leafMustExist: true),
                      let data = try? readFile(url, limit: Self.rawScanFileSizeLimit) else { continue }
                scanned += 1
                hits.append(contentsOf: rawKeywordHits(data: data, relativePath: relativePath,
                                                       limit: Self.hitCountLimit - hits.count))
            }
            if hits.count > Self.hitCountLimit {
                hits = Array(hits.prefix(Self.hitCountLimit))
                truncated = true
            }
            hits.sort {
                if $0.isWritable != $1.isWritable { return $0.isWritable }
                if $0.relativePath != $1.relativePath { return $0.relativePath < $1.relativePath }
                return $0.displayKeyPath < $1.displayKeyPath
            }
            GlassSandboxRecordDiagnostic(GL("探测扫描 \(app.name)：文件 \(scanned)，命中 \(hits.count)，跳过 \(skipped)，解析失败 \(parseFailures)"))
            return ProbeScanResult(container: root, hits: hits, filesScanned: scanned,
                                   filesSkipped: skipped, parseFailures: parseFailures, truncated: truncated)
        }
    }

    /// 浅层枚举候选 plist/JSON：限深度、限大小、跳过重型/隐藏目录与符号链接。
    private func collectFiles(root: String, relativeDir: String, depth: Int, maxDepth: Int,
                              files: inout [String], skipped: inout Int, truncated: inout Bool) {
        guard depth <= maxDepth else { return }
        let directory = URL(fileURLWithPath: root).appendingPathComponent(relativeDir)
        guard let entries = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return }
        for entry in entries.sorted() {
            if files.count >= Self.scanFileCountLimit { truncated = true; return }
            if entry.hasPrefix(".") { continue }
            let relativePath = relativeDir + "/" + entry
            var info = stat()
            guard lstat(root + "/" + relativePath, &info) == 0 else { continue }
            let type = info.st_mode & S_IFMT
            if type == S_IFDIR {
                if Self.heavyDirectories.contains(entry.lowercased()) { continue }
                collectFiles(root: root, relativeDir: relativePath, depth: depth + 1, maxDepth: maxDepth,
                             files: &files, skipped: &skipped, truncated: &truncated)
            } else if type == S_IFREG {
                let ext = (entry as NSString).pathExtension.lowercased()
                guard ext == "plist" || ext == "json" else { continue }
                if info.st_size > off_t(Self.scanFileSizeLimit) { skipped += 1; continue }
                files.append(relativePath)
            }
            // 符号链接与其他类型一律不跟随、不读取。
        }
    }

    private func collectHits(value: Any, relativePath: String, keyPath: [ProbeKeyComponent],
                             depth: Int, budget: inout Int, hits: inout [ProbeHit]) {
        guard depth <= Self.valueDepthLimit, budget > 0, hits.count <= Self.hitCountLimit else { return }
        budget -= 1
        if let dictionary = value as? [String: Any] {
            for key in dictionary.keys.sorted() {
                guard let child = dictionary[key] else { continue }
                let childPath = keyPath + [.key(key)]
                if Self.keywords.contains(where: { key.lowercased().contains($0) }) {
                    let classified = classify(child)
                    hits.append(ProbeHit(relativePath: relativePath, keyPath: childPath,
                                         kind: classified.kind, preview: classified.preview,
                                         boolValue: classified.boolValue))
                }
                collectHits(value: child, relativePath: relativePath, keyPath: childPath,
                            depth: depth + 1, budget: &budget, hits: &hits)
            }
        } else if let array = value as? [Any] {
            for (index, child) in array.enumerated() {
                collectHits(value: child, relativePath: relativePath, keyPath: keyPath + [.index(index)],
                            depth: depth + 1, budget: &budget, hits: &hits)
            }
        } else if let string = value as? String, depth < Self.valueDepthLimit,
                  let data = string.data(using: .utf8), data.count >= 2, data.count <= Self.scanFileSizeLimit,
                  let inner = try? JSONSerialization.jsonObject(with: data, options: []),
                  inner is [String: Any] || inner is [Any] {
            // 字符串化 JSON 下钻（淘宝 content / B站 prod_data 同类形态）：内层命中
            // 记录外层键路径 + 内层键路径，翻转时重写内层 JSON 再塞回字符串。
            collectInnerHits(value: inner, relativePath: relativePath, outerKeyPath: keyPath,
                             innerKeyPath: [], depth: depth + 1, budget: &budget, hits: &hits)
        }
    }

    private func collectInnerHits(value: Any, relativePath: String, outerKeyPath: [ProbeKeyComponent],
                                  innerKeyPath: [ProbeKeyComponent], depth: Int,
                                  budget: inout Int, hits: inout [ProbeHit]) {
        guard depth <= Self.valueDepthLimit, budget > 0, hits.count <= Self.hitCountLimit else { return }
        budget -= 1
        if let dictionary = value as? [String: Any] {
            for key in dictionary.keys.sorted() {
                guard let child = dictionary[key] else { continue }
                let childPath = innerKeyPath + [.key(key)]
                if Self.keywords.contains(where: { key.lowercased().contains($0) }) {
                    let classified = classify(child)
                    hits.append(ProbeHit(relativePath: relativePath, keyPath: outerKeyPath,
                                         kind: classified.kind, preview: classified.preview,
                                         boolValue: classified.boolValue, innerKeyPath: childPath))
                }
                collectInnerHits(value: child, relativePath: relativePath, outerKeyPath: outerKeyPath,
                                 innerKeyPath: childPath, depth: depth + 1, budget: &budget, hits: &hits)
            }
        } else if let array = value as? [Any] {
            for (index, child) in array.enumerated() {
                collectInnerHits(value: child, relativePath: relativePath, outerKeyPath: outerKeyPath,
                                 innerKeyPath: innerKeyPath + [.index(index)], depth: depth + 1,
                                 budget: &budget, hits: &hits)
            }
        }
    }

    // MARK: - MMKV / SQLite 原始字节只读扫描（2.3.0 自写）

    /// 收集疑似 MMKV/SQLite 文件：.sqlite/.db/.mmkv 后缀，或路径含 mmkv/MMKV/MMappedKV
    /// 的无后缀普通文件。限深度、限大小、跳重型目录与符号链接。
    private func collectRawFiles(root: String, relativeDir: String, depth: Int, maxDepth: Int,
                                 files: inout [String]) {
        guard depth <= maxDepth, files.count < 200 else { return }
        let directory = URL(fileURLWithPath: root).appendingPathComponent(relativeDir)
        guard let entries = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return }
        for entry in entries.sorted() {
            if files.count >= 200 { return }
            if entry.hasPrefix(".") { continue }
            let relativePath = relativeDir + "/" + entry
            var info = stat()
            guard lstat(root + "/" + relativePath, &info) == 0 else { continue }
            let type = info.st_mode & S_IFMT
            if type == S_IFDIR {
                if Self.heavyDirectories.contains(entry.lowercased()) { continue }
                collectRawFiles(root: root, relativeDir: relativePath, depth: depth + 1,
                                maxDepth: maxDepth, files: &files)
            } else if type == S_IFREG {
                let ext = (entry as NSString).pathExtension.lowercased()
                let lowered = relativePath.lowercased()
                let isRaw = ["sqlite", "sqlite3", "db", "mmkv"].contains(ext)
                    || ((lowered.contains("mmkv") || lowered.contains("mmappedkv")) && ext.isEmpty)
                guard isRaw, info.st_size > 0, info.st_size <= off_t(Self.rawScanFileSizeLimit) else { continue }
                files.append(relativePath)
            }
        }
    }

    /// 在原始字节里找关键词（ASCII 小写化匹配），命中只展示偏移与可打印上下文。
    /// MMKV/SQLite 改字节会破坏 CRC/索引，故永不写入；用户确认键后走自定义键或等已验证模块。
    private func rawKeywordHits(data: Data, relativePath: String, limit: Int) -> [ProbeHit] {
        guard limit > 0 else { return [] }
        let bytes = [UInt8](data)
        let lowered = bytes.map { ($0 >= 65 && $0 <= 90) ? $0 + 32 : $0 }
        var found: [ProbeHit] = []
        var seenOffsets: Set<Int> = []
        for keyword in Self.keywords {
            let needle = [UInt8](keyword.utf8)
            guard needle.count <= lowered.count else { continue }
            var start = 0
            while found.count < limit, start + needle.count <= lowered.count {
                var matched = false
                var offset = start
                while offset + needle.count <= lowered.count {
                    if Array(lowered[offset..<(offset + needle.count)]) == needle { matched = true; break }
                    offset += 1
                }
                guard matched else { break }
                if seenOffsets.insert(offset).inserted {
                    let lo = max(0, offset - 24)
                    let hi = min(bytes.count, offset + needle.count + 40)
                    let context = String(bytes: bytes[lo..<hi].map { ($0 >= 32 && $0 < 127) ? $0 : 46 },
                                         encoding: .ascii) ?? ""
                    found.append(ProbeHit(relativePath: relativePath,
                                          keyPath: [.key("raw@\(offset)")],
                                          kind: .other,
                                          preview: GL("原始字节命中（只展示）：…\(context)…"),
                                          boolValue: nil))
                }
                start = offset + needle.count
            }
            if found.count >= limit { break }
        }
        return found
    }

    // MARK: - 解析 / 序列化 / 值分类

    private enum ProbeFileFormat {
        case plist(PropertyListSerialization.PropertyListFormat)
        case json(pretty: Bool)
    }

    private func parse(data: Data, relativePath: String) throws -> (root: Any, format: ProbeFileFormat) {
        let ext = (relativePath as NSString).pathExtension.lowercased()
        if ext == "json" {
            let root = try JSONSerialization.jsonObject(with: data, options: [])
            let pretty = data.contains(UInt8(ascii: "\n"))
            return (root, .json(pretty: pretty))
        }
        var format = PropertyListSerialization.PropertyListFormat.xml
        let root = try PropertyListSerialization.propertyList(from: data, options: [], format: &format)
        return (root, .plist(format))
    }

    private func serialize(root: Any, format: ProbeFileFormat) throws -> Data {
        switch format {
        case .plist(let plistFormat):
            // 保持原格式（xml/binary/openStep 原样回写），不改变文件形态。
            return try PropertyListSerialization.data(fromPropertyList: root, format: plistFormat, options: 0)
        case .json(let pretty):
            // JSON 字典键序经 Foundation 往返不保证不变；内容语义不变，备份可完整还原原字节。
            return try JSONSerialization.data(withJSONObject: root,
                                              options: pretty ? [.prettyPrinted] : [])
        }
    }

    private func isBool(_ value: Any) -> Bool {
        // plist/JSON 里的布尔都是 __NSCFBoolean；先确认是 NSNumber 再比 CF 类型，
        // 避免把数字 0/1 误判为布尔。
        guard value is NSNumber else { return false }
        return CFGetTypeID(value as AnyObject) == CFBooleanGetTypeID()
    }

    private func classify(_ value: Any) -> (kind: ProbeValueKind, preview: String, boolValue: Bool?) {
        if isBool(value), let number = value as? NSNumber {
            let flag = number.boolValue
            return (.bool, flag ? "true" : "false", flag)
        }
        if let string = value as? String {
            let lowered = string.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if lowered == "true" || lowered == "false" {
                return (.stringBool, "\"\(string)\"", lowered == "true")
            }
            return (.string, "\"\(String(string.prefix(80)))\"", nil)
        }
        if let number = value as? NSNumber {
            return (.number, number.stringValue, nil)
        }
        if let array = value as? [Any] {
            return (.array, GL("数组（\(array.count) 项）"), nil)
        }
        if let dictionary = value as? [String: Any] {
            return (.dictionary, GL("字典（\(dictionary.count) 项）"), nil)
        }
        if let data = value as? Data {
            return (.data, GL("数据（\(data.count) 字节）"), nil)
        }
        if let date = value as? Date {
            return (.date, DateFormatter.localizedString(from: date, dateStyle: .medium, timeStyle: .medium), nil)
        }
        if value is NSNull {
            return (.null, "null", nil)
        }
        return (.other, String(describing: type(of: value)), nil)
    }

    private func valueAt(root: Any, keyPath: [ProbeKeyComponent]) -> Any? {
        var cursor: Any = root
        for component in keyPath {
            switch component {
            case .key(let name):
                guard let dictionary = cursor as? [String: Any], let next = dictionary[name] else { return nil }
                cursor = next
            case .index(let index):
                guard let array = cursor as? [Any], array.indices.contains(index) else { return nil }
                cursor = array[index]
            }
        }
        return cursor
    }

    /// 沿键路径重建容器并写入新值。allowCreateLeaf 时允许在已存在的父字典里新建叶子键
    /// （仅自定义键入口用；翻转命中时叶子必须已存在）。路径走不通返回 nil。
    private func settingValue(root: Any, keyPath: [ProbeKeyComponent], newValue: Any,
                              allowCreateLeaf: Bool) -> Any? {
        guard let first = keyPath.first else { return newValue }
        let rest = Array(keyPath.dropFirst())
        switch first {
        case .key(let name):
            guard var dictionary = root as? [String: Any] else { return nil }
            if rest.isEmpty {
                guard dictionary[name] != nil || allowCreateLeaf else { return nil }
                dictionary[name] = newValue
                return dictionary
            }
            guard let child = dictionary[name],
                  let updated = settingValue(root: child, keyPath: rest, newValue: newValue,
                                             allowCreateLeaf: allowCreateLeaf) else { return nil }
            dictionary[name] = updated
            return dictionary
        case .index(let index):
            guard var array = root as? [Any], array.indices.contains(index),
                  let updated = settingValue(root: array[index], keyPath: rest, newValue: newValue,
                                             allowCreateLeaf: allowCreateLeaf) else { return nil }
            array[index] = updated
            return array
        }
    }

    // MARK: - 备份

    private static let manifestName = "ProbeManifest.plist"

    private func timestampName(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return formatter.string(from: date)
    }

    /// 写前完整备份原文件到 Documents/Backups/Probe/<bundle>/<时间戳>/<相对路径>，
    /// 并写清单（bundle/容器/相对路径/摘要/类型/时间）。备份回读一致才允许继续写。
    @discardableResult
    private func backup(original: Data, app: ProbeApp, container: String,
                        relativePath: String, summary: String, kind: String) throws -> URL {
        let bundle = try bundleID(of: app)
        let base = backupRoot.appendingPathComponent(bundle, isDirectory: true)
        var directory = base.appendingPathComponent(timestampName(Date()), isDirectory: true)
        var suffix = 2
        while FileManager.default.fileExists(atPath: directory.path) {
            directory = base.appendingPathComponent(timestampName(Date()) + "-\(suffix)", isDirectory: true)
            suffix += 1
        }
        let fileURL = directory.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try original.write(to: fileURL, options: .withoutOverwriting)
        guard try Data(contentsOf: fileURL) == original else {
            throw issue(GL("备份回读失败，未修改目标文件。"))
        }
        let manifest: [String: Any] = ["bundle": bundle, "container": container,
                                       "relativePath": relativePath, "summary": summary,
                                       "kind": kind, "date": Date()]
        let manifestData = try PropertyListSerialization.data(fromPropertyList: manifest, format: .binary, options: 0)
        try manifestData.write(to: directory.appendingPathComponent(Self.manifestName), options: .atomic)
        return directory
    }

    private func readManifest(at directory: URL) -> [String: Any]? {
        let url = directory.appendingPathComponent(Self.manifestName)
        guard let data = try? Data(contentsOf: url),
              let value = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        return value
    }

    /// 最近一次可还原备份（跳过还原前自动快照，避免还原目标被快照顶掉）。
    func latestBackup(app: ProbeApp) -> ProbeBackupInfo? {
        guard let bundle = app.bundleID else { return nil }
        let base = backupRoot.appendingPathComponent(bundle, isDirectory: true)
        guard let entries = try? FileManager.default.contentsOfDirectory(atPath: base.path) else { return nil }
        for name in entries.sorted(by: >) {
            let directory = base.appendingPathComponent(name, isDirectory: true)
            guard let manifest = readManifest(at: directory),
                  manifest["bundle"] as? String == bundle,
                  (manifest["kind"] as? String) != "preRestore",
                  let relativePath = manifest["relativePath"] as? String else { continue }
            return ProbeBackupInfo(directoryName: name,
                                   date: manifest["date"] as? Date,
                                   relativePath: relativePath,
                                   summary: manifest["summary"] as? String ?? "")
        }
        return nil
    }

    // MARK: - 写入事务（备份 → 写 → 回读校验 → 失败回滚）

    /// transform 收到原文件字节，返回待写字节与回读校验闭包。
    private func transact(app: ProbeApp, container: String, relativePath: String,
                          summary: String, kind: String,
                          transform: (Data) throws -> (output: Data, verify: (Data) throws -> Bool)) throws -> String {
        try withAccess(app: app, container: container) { root in
            let target = try safePath(root: root, relativePath: relativePath, leafMustExist: true)
            let original = try readFile(target, limit: Self.writeFileSizeLimit)
            let (output, verify) = try transform(original)
            guard output != original else { return GL("值未变化，未写入文件。") }
            let backupDirectory = try backup(original: original, app: app, container: root,
                                             relativePath: relativePath, summary: summary, kind: kind)
            // 备份之后、写入之前再确认文件没被目标 App 改动，避免覆盖其新写入。
            guard try readFile(target, limit: Self.writeFileSizeLimit) == original else {
                throw issue(GL("\(app.name) 配置在读取后发生变化，请完全退出 \(app.name) 后重试。原文件备份在：\(backupDirectory.path)"))
            }
            let attributes = try FileManager.default.attributesOfItem(atPath: target.path)
            do {
                try write(output, to: target, attributes: attributes)
                let readback = try readFile(target, limit: Self.writeFileSizeLimit)
                guard readback == output, try verify(readback) else {
                    throw issue(GL("写入后的配置回读不一致。"))
                }
            } catch {
                let failure = error.localizedDescription
                do {
                    _ = try safePath(root: root, relativePath: relativePath, leafMustExist: true)
                    try write(original, to: target, attributes: attributes)
                    guard try readFile(target, limit: Self.writeFileSizeLimit) == original else {
                        throw issue(GL("回滚回读不一致。"))
                    }
                } catch {
                    throw issue(failure + GL("。回滚未完成，原文件保存在：\(backupDirectory.path)"))
                }
                throw issue(failure + GL("。已恢复本次操作前的文件。"))
            }
            GlassSandboxRecordDiagnostic(GL("探测写入 \(app.name) \(relativePath)：\(summary)"))
            return GL("已写入并通过回读校验（\(summary)），原文件备份在 \(backupDirectory.lastPathComponent)。请重新打开 \(app.name) 查看效果；若被服务端写回，属该 App 的同步行为。")
        }
    }

    private func write(_ data: Data, to url: URL, attributes: [FileAttributeKey: Any]) throws {
        try data.write(to: url, options: .atomic)
        var keep: [FileAttributeKey: Any] = [.posixPermissions: attributes[.posixPermissions] ?? 0o600]
#if os(iOS)
        keep[.protectionKey] = attributes[.protectionKey]
#endif
        try FileManager.default.setAttributes(keep, ofItemAtPath: url.path)
    }

    // MARK: - 翻转命中条目

    /// 翻转一条扫描命中：仅布尔 / "true"/"false" 字符串可写，其他类型只展示不写。
    /// 写入前重读并核对当前值仍与扫描时一致，变了就要求重扫，不盲写。
    func toggle(app: ProbeApp, container: String, hit: ProbeHit) throws -> String {
        guard hit.isWritable, let scannedValue = hit.boolValue else {
            throw issue(GL("该条目是\(hit.kind.label)类型，只展示不写入。"))
        }
        let summary = "\(hit.displayKeyPath): \(scannedValue) → \(!scannedValue)"
        return try transact(app: app, container: container, relativePath: hit.relativePath,
                            summary: summary, kind: "toggle") { original in
            let parsed = try parse(data: original, relativePath: hit.relativePath)
            if !hit.innerKeyPath.isEmpty {
                // 字符串化 JSON 内层翻转：外层字符串 -> 内层 JSON -> 翻转 -> 重序列化塞回。
                guard let outer = valueAt(root: parsed.root, keyPath: hit.keyPath) as? String,
                      let innerData = outer.data(using: .utf8),
                      let inner = try? JSONSerialization.jsonObject(with: innerData, options: []),
                      let current = valueAt(root: inner, keyPath: hit.innerKeyPath) else {
                    throw issue(GL("内层 JSON 键路径已不存在，请重新扫描。"))
                }
                let classified = classify(current)
                guard classified.kind.isWritable, let currentValue = classified.boolValue,
                      currentValue == scannedValue else {
                    throw issue(GL("内层键的值在扫描后已变化，请重新扫描后再操作。"))
                }
                let newValue: Any = classified.kind == .bool ? !currentValue : (!currentValue ? "true" : "false")
                guard let updatedInner = settingValue(root: inner, keyPath: hit.innerKeyPath,
                                                      newValue: newValue, allowCreateLeaf: false),
                      let updatedData = try? JSONSerialization.data(withJSONObject: updatedInner, options: []),
                      let updatedString = String(data: updatedData, encoding: .utf8),
                      let updated = settingValue(root: parsed.root, keyPath: hit.keyPath,
                                                 newValue: updatedString, allowCreateLeaf: false) else {
                    throw issue(GL("内层 JSON 无法写入，请重新扫描。"))
                }
                let output = try serialize(root: updated, format: parsed.format)
                return (output: output, verify: { readback in
                    let reparsed = try parse(data: readback, relativePath: hit.relativePath)
                    guard let outer = valueAt(root: reparsed.root, keyPath: hit.keyPath) as? String,
                          let data = outer.data(using: .utf8),
                          let inner = try? JSONSerialization.jsonObject(with: data, options: []),
                          let value = valueAt(root: inner, keyPath: hit.innerKeyPath) else { return false }
                    return classify(value).boolValue == !scannedValue
                })
            }
            guard let current = valueAt(root: parsed.root, keyPath: hit.keyPath) else {
                throw issue(GL("键路径已不存在，请重新扫描。"))
            }
            let classified = classify(current)
            guard classified.kind.isWritable, let currentValue = classified.boolValue else {
                throw issue(GL("该键当前是\(classified.kind.label)类型，只展示不写入。"))
            }
            guard currentValue == scannedValue else {
                throw issue(GL("该键的值在扫描后已变化（现为 \(currentValue)），请重新扫描后再操作。"))
            }
            let newValue: Any = classified.kind == .bool ? !currentValue : (!currentValue ? "true" : "false")
            guard let updated = settingValue(root: parsed.root, keyPath: hit.keyPath,
                                             newValue: newValue, allowCreateLeaf: false) else {
                throw issue(GL("键路径无法写入，请重新扫描。"))
            }
            let output = try serialize(root: updated, format: parsed.format)
            return (output: output, verify: { readback in
                let reparsed = try parse(data: readback, relativePath: hit.relativePath)
                guard let value = valueAt(root: reparsed.root, keyPath: hit.keyPath) else { return false }
                return classify(value).boolValue == !scannedValue
            })
        }
    }

    // MARK: - 自定义键入口

    /// 用户手填相对路径 + 键名 + 值。路径只允许 Library/Preferences/ 或 Documents/ 下的
    /// 已存在 plist/JSON（不新建猜测文件）；键名先按顶层完整键名匹配（含带点的键名），
    /// 否则按点分路径在字典里逐层找，父字典存在时可新建叶子键。
    /// 已有值类型与所填类型不匹配时拒绝（布尔可写布尔/字符串布尔，字符串写字符串，数字写数字）。
    /// 数字须为有限数：Double("inf")/Double("nan")/溢出（如 1e999）解析成功但拒绝写入。
    func writeCustom(app: ProbeApp, container: String?, relativePath: String,
                     keyName: String, value: ProbeCustomValue) throws -> String {
        if case .number(let number) = value, !number.isFinite {
            throw issue(GL("数字值必须是有限数，不能写入 inf 或 nan。"))
        }
        let parts = try validateRelativePath(relativePath)
        let ext = (relativePath as NSString).pathExtension.lowercased()
        let underPreferences = parts.count >= 3 && parts[0] == "Library" && parts[1] == "Preferences"
        let underDocuments = parts.count >= 2 && parts[0] == "Documents"
        guard underPreferences || underDocuments, ext == "plist" || ext == "json" else {
            throw issue(GL("自定义路径只允许 Library/Preferences/ 或 Documents/ 下的 .plist/.json 文件。"))
        }
        let key = keyName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw issue(GL("键名不能为空。")) }
        let root: String
        if let container {
            root = container
        } else {
            root = try resolveContainer(app: app)
        }
        let summary = "\(key) = \(value.display)（自定义）"
        return try transact(app: app, container: root, relativePath: relativePath,
                            summary: summary, kind: "custom") { original in
            let parsed = try parse(data: original, relativePath: relativePath)
            guard let dictionary = parsed.root as? [String: Any] else {
                throw issue(GL("该文件顶层不是字典，自定义键入口无法写入。"))
            }
            let keyPath: [ProbeKeyComponent]
            if dictionary[key] != nil {
                keyPath = [.key(key)]
            } else {
                let components = key.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
                guard components.allSatisfy({ !$0.isEmpty }) else { throw issue(GL("键名不合法：\(key)")) }
                keyPath = components.map { .key($0) }
            }
            if let existing = valueAt(root: parsed.root, keyPath: keyPath) {
                let kind = classify(existing).kind
                let compatible: Bool
                switch value {
                case .bool: compatible = kind == .bool || kind == .stringBool
                case .string: compatible = kind == .string || kind == .stringBool
                case .number: compatible = kind == .number
                }
                guard compatible else {
                    throw issue(GL("已有值是\(kind.label)类型，与所填类型不匹配，未写入。"))
                }
                // 已有字符串布尔且填布尔时，保持字符串形态写回。
                let newValue: Any = (kind == .stringBool && valueIsBool(value))
                    ? (value.display) : value.foundationValue
                guard let updated = settingValue(root: parsed.root, keyPath: keyPath,
                                                 newValue: newValue, allowCreateLeaf: false) else {
                    throw issue(GL("键路径无法写入。"))
                }
                let output = try serialize(root: updated, format: parsed.format)
                return (output: output, verify: { readback in
                    let reparsed = try parse(data: readback, relativePath: relativePath)
                    guard let written = valueAt(root: reparsed.root, keyPath: keyPath) else { return false }
                    return valuesMatch(written, value)
                })
            }
            // 键不存在：父字典存在才新建叶子键，不凭空建整棵路径。
            guard let updated = settingValue(root: parsed.root, keyPath: keyPath,
                                             newValue: value.foundationValue, allowCreateLeaf: true) else {
                throw issue(GL("键不存在且父路径不是已有字典，未写入猜测路径。"))
            }
            let output = try serialize(root: updated, format: parsed.format)
            return (output: output, verify: { readback in
                let reparsed = try parse(data: readback, relativePath: relativePath)
                guard let written = valueAt(root: reparsed.root, keyPath: keyPath) else { return false }
                return valuesMatch(written, value)
            })
        }
    }

    private func valueIsBool(_ value: ProbeCustomValue) -> Bool {
        if case .bool = value { return true }
        return false
    }

    private func valuesMatch(_ written: Any, _ expected: ProbeCustomValue) -> Bool {
        switch expected {
        case .bool(let flag): return classify(written).boolValue == flag
        case .string(let text): return (written as? String) == text
        case .number(let number):
            guard !isBool(written), let writtenNumber = written as? NSNumber else { return false }
            return writtenNumber.doubleValue == number
        }
    }

    // MARK: - 实验模式（2.4.0 自写候选键）

    /// 实验模式候选键：无实证键 App 的常见命名变体（蛇形/驼峰/点分/前缀式），
    /// 全部写布尔 true。纯猜测、未保证生效；已有非布尔值的同名键跳过不覆盖。
    static let experimentCandidateKeys: [String] = [
        "liquid_glass", "liquidGlass", "liquid_glass_enabled", "liquidGlassEnabled",
        "enable_liquid_glass", "enableLiquidGlass", "ios_liquid_glass", "ios_liquid_glass_enable",
        "liquid_glass_enable", "use_liquid_glass", "liquid_glass_ui", "liquid_glass_tabbar",
        "liquid_glass_tab_bar", "tabbar_liquid_glass", "tab_bar_liquid_glass",
        "solarium", "solarium_enabled", "enable_solarium", "use_solarium",
        "glass_ui", "glassUI", "glass_enabled", "enable_glass", "glass_tabbar", "glass_tab_bar",
        "ios26_liquid_glass", "ios26_glass", "ios26_redesign", "ios26_ui", "ios_26_liquid_glass",
        "ios27_liquid_glass", "ios27_glass", "ios27_redesign",
        "redesign_enabled", "enable_redesign", "new_ui_enabled", "adaptive_layout_enabled",
        "duo_glass", "duo_liquid_glass", "foldable_liquid_glass", "liquid_glass_foldable",
        "com.apple.SwiftUI.IgnoreSolariumLinkedOnCheck",
        "com.apple.SwiftUI.IgnoreSolariumOptOut",
        "com.apple.SwiftUI.IgnoreSolariumHardwareCheck"
    ]

    /// 底部悬浮播放栏冲突键（2.5.2 修复网易云底部播放点不开）：
    /// 网易云等音乐 App 的迷你播放栏悬浮在底栏上方，tabbar/redesign/
    /// adaptive_layout/new_ui 类键会改底栏布局或加一层玻璃底栏，
    /// 透明覆盖层盖住播放栏导致点不开；solarium 与 com.apple.SwiftUI.*
    /// 系统门控键写进单个 App 偏好会强开系统玻璃组件，同样可能拦截触摸。
    /// 这类 App 只写纯 liquid_glass 命名键，冲突键一律排除。
    static let floatingPlayerBundleIDs: Set<String> = [
        "com.netease.cloudmusic", "com.tencent.QQMusic", "com.kugou.kugou1002"
    ]
    static func isConflictKey(_ key: String) -> Bool {
        // 归一化后匹配，覆盖 tab_bar/tab-bar/adaptiveLayout/newUI 等变体
        let k = key.lowercased().filter { $0.isLetter || $0.isNumber }
        if k.contains("tabbar") || k.contains("redesign") || k.contains("adaptivelayout")
            || k.contains("newui") || k.contains("solarium") || k.contains("ignoresolarium") { return true }
        // 热更新配置的额外排除子串（config experiment.excludeKeySubstrings）
        return HotUpdateStore.shared.excludeKeySubstrings.contains {
            let s = $0.lowercased().filter { $0.isLetter || $0.isNumber }
            return !s.isEmpty && k.contains(s)
        }
    }
    /// 实际写入的候选键（2.5.3 全软件方案）：所有 App 一律排除冲突键
    /// （tabbar/redesign/adaptive/new_ui/solarium/com.apple.SwiftUI.*），
    /// 只写纯 liquid_glass/glass/duo/foldable 命名键，避免玻璃底栏盖住
    /// 悬浮播放栏、底栏按钮点不开。没有公开代码的软件也用这套自写方案适配。
    /// 实验写入键数上限：真机曾一次写 187 键，太多没必要且增加副作用面。
    /// 远程热更新方案键排最前保证生效，其后内置纯命名键与自写方案补齐到上限。
    static let experimentKeyLimit = 40
    static func experimentKeys(for bundle: String) -> [String] {
        var seen = Set<String>()
        let ordered = (HotUpdateStore.shared.remoteKeys(for: bundle)
            + experimentCandidateKeys + LiquidScheme.keys(for: bundle))
            .filter { !isConflictKey($0) && seen.insert($0).inserted }
        return Array(ordered.prefix(experimentKeyLimit))
    }
    /// 全部实验生成键（不截断），供底部播放栏修复时精确识别“我们写过的冲突键”，
    /// 不误删 App 自己的键。
    static func allExperimentGeneratedKeys(for bundle: String) -> Set<String> {
        Set(experimentCandidateKeys + LiquidScheme.keys(for: bundle)
            + HotUpdateStore.shared.remoteKeys(for: bundle))
    }

    /// 定点修复底部播放栏点不开：只删冲突键，保留其它实验键，不做整文件还原。
    /// 写前备份、写后回读、失败回滚，与实验写入同一事务。
    func repairFloatingPlayer(app: ProbeApp, container: String?) throws -> String {
        let bundle = try bundleID(of: app)
        let relativePath = "Library/Preferences/\(bundle).plist"
        let root = try container ?? resolveContainer(app: app)
        return try withAccess(app: app, container: root) { containerRoot in
            let target = try safePath(root: containerRoot, relativePath: relativePath, leafMustExist: false)
            guard FileManager.default.fileExists(atPath: target.path),
                  let original = try? readFile(target, limit: Self.writeFileSizeLimit),
                  let parsed = try? PropertyListSerialization.propertyList(from: original, format: nil),
                  var dictionary = parsed as? [String: Any] else {
                return GL("未找到偏好文件，无冲突键可修。若仍点不开，请关系统 Solarium 全局开关后重开 \(app.name)。")
            }
            let generated = Self.allExperimentGeneratedKeys(for: bundle)
            let removed = dictionary.keys.filter { generated.contains($0) && Self.isConflictKey($0) }
            guard !removed.isEmpty else {
                return GL("偏好里没有冲突键。若仍点不开，多半是系统 Solarium 全局开关的玻璃底栏盖住播放栏，请关掉它后完全退出并重开 \(app.name)。")
            }
            removed.forEach { dictionary.removeValue(forKey: $0) }
            let output = try PropertyListSerialization.data(fromPropertyList: dictionary, format: .binary, options: 0)
            let summary = GL("修复底部播放栏：删除 \(removed.count) 个冲突键")
            let backupDirectory = try backup(original: original, app: app, container: containerRoot,
                                             relativePath: relativePath, summary: summary, kind: "repair")
            let attributes = try FileManager.default.attributesOfItem(atPath: target.path)
            do {
                try write(output, to: target, attributes: attributes)
                let readback = try readFile(target, limit: Self.writeFileSizeLimit)
                guard let reparsed = try PropertyListSerialization.propertyList(from: readback, format: nil) as? [String: Any],
                      !reparsed.keys.contains(where: { generated.contains($0) && Self.isConflictKey($0) }) else {
                    throw issue(GL("修复回读不一致。"))
                }
            } catch {
                let failure = error.localizedDescription
                do { try write(original, to: target, attributes: attributes) }
                catch { throw issue(failure + GL("。回滚未完成，原文件保存在：\(backupDirectory.path)")) }
                throw issue(failure + GL("。已恢复修复前的文件。"))
            }
            GlassSandboxRecordDiagnostic(GL("修复底部播放栏 \(app.name)：删冲突键 \(removed.count)"))
            return GL("已删 \(removed.count) 个冲突键（底栏/重设计/Solarium 类），其它实验键保留。请完全退出并重新打开 \(app.name)，底部播放栏应可点开；若仍不行，再关系统 Solarium 全局开关。")
        }
    }

    /// 实验模式：把候选键批量写入目标 App 的偏好 plist
    /// （Library/Preferences/<bundle>.plist，不存在则新建）。写前完整备份、
    /// 写后回读校验、失败回滚；还原走「还原最近备份」。
    func applyExperiment(app: ProbeApp, container: String?) throws -> String {
        let bundle = try bundleID(of: app)
        let relativePath = "Library/Preferences/\(bundle).plist"
        let root = try container ?? resolveContainer(app: app)
        return try withAccess(app: app, container: root) { containerRoot in
            let target = try safePath(root: containerRoot, relativePath: relativePath, leafMustExist: false)
            let exists = FileManager.default.fileExists(atPath: target.path)
            let original = exists ? try readFile(target, limit: Self.writeFileSizeLimit) : nil
            var dictionary: [String: Any] = [:]
            var format = PropertyListSerialization.PropertyListFormat.binary
            if let original {
                var parsedFormat = PropertyListSerialization.PropertyListFormat.xml
                let parsed = try PropertyListSerialization.propertyList(from: original, options: [], format: &parsedFormat)
                guard let existing = parsed as? [String: Any] else {
                    throw issue(GL("偏好文件顶层不是字典，实验模式未写入。"))
                }
                dictionary = existing
                format = parsedFormat
            }
            var written = 0
            var skipped = 0
            for key in Self.experimentKeys(for: bundle) {
                if let existing = dictionary[key] {
                    if isBool(existing), let number = existing as? NSNumber {
                        if !number.boolValue { dictionary[key] = true; written += 1 }
                    } else { skipped += 1 }
                } else {
                    dictionary[key] = true
                    written += 1
                }
            }
            guard written > 0 else {
                return GL("实验候选键已全部存在，未重复写入。实验未保证生效。")
            }
            let output = try PropertyListSerialization.data(fromPropertyList: dictionary, format: format, options: 0)
            let summary = GL("实验模式写入 \(written) 个候选键（跳过 \(skipped) 个已有非布尔键）")
            let backupDirectory = try backup(original: original ?? Data(), app: app, container: containerRoot,
                                             relativePath: relativePath, summary: summary,
                                             kind: exists ? "experiment" : "experimentAbsent")
            let attributes: [FileAttributeKey: Any] = exists
                ? try FileManager.default.attributesOfItem(atPath: target.path)
                : [.posixPermissions: 0o600]
            do {
                try write(output, to: target, attributes: attributes)
                let readback = try readFile(target, limit: Self.writeFileSizeLimit)
                guard readback == output,
                      let reparsed = try PropertyListSerialization.propertyList(from: readback, format: nil) as? [String: Any],
                      Self.experimentKeys(for: bundle).allSatisfy({ key in
                          guard let value = reparsed[key] else { return true }
                          return !isBool(value) || (value as? NSNumber)?.boolValue == true
                      }) else {
                    throw issue(GL("实验写入回读不一致。"))
                }
            } catch {
                let failure = error.localizedDescription
                do {
                    if let original {
                        try write(original, to: target, attributes: attributes)
                    } else {
                        try FileManager.default.removeItem(at: target)
                    }
                } catch {
                    throw issue(failure + GL("。回滚未完成，原文件保存在：\(backupDirectory.path)"))
                }
                throw issue(failure + GL("。已恢复实验前的文件。"))
            }
            GlassSandboxRecordDiagnostic(GL("实验模式 \(app.name)：写入 \(written) 键，跳过 \(skipped)"))
            return GL("实验模式已写入 \(written) 个候选键到 \(relativePath)（跳过 \(skipped) 个），原文件备份在 \(backupDirectory.lastPathComponent)，可用「还原最近备份」撤销。实验未保证生效，请完全退出并重新打开 \(app.name) 查看。")
        }
    }

    // MARK: - 还原最近备份

    /// 把最近一次备份的原文件写回目标容器。还原前先把当前文件快照为 preRestore 备份
    /// （不参与「最近备份」判定），写后回读校验，失败回滚到还原前状态。
    func restoreLatest(app: ProbeApp) throws -> String {
        let bundle = try bundleID(of: app)
        guard let info = latestBackup(app: app) else {
            throw issue(GL("\(app.name) 还没有可还原的探测备份。"))
        }
        let directory = backupRoot.appendingPathComponent(bundle, isDirectory: true)
            .appendingPathComponent(info.directoryName, isDirectory: true)
        guard let manifest = readManifest(at: directory),
              manifest["bundle"] as? String == bundle,
              let relativePath = manifest["relativePath"] as? String else {
            throw issue(GL("备份清单损坏，未还原。"))
        }
        _ = try validateRelativePath(relativePath)
        let backupData = try Data(contentsOf: directory.appendingPathComponent(relativePath))
        let container = try resolveContainer(app: app)
        return try withAccess(app: app, container: container) { root in
            let target = try safePath(root: root, relativePath: relativePath, leafMustExist: false)
            let exists = FileManager.default.fileExists(atPath: target.path)
            let current = exists ? try readFile(target, limit: Self.writeFileSizeLimit) : nil
            if let current {
                try backup(original: current, app: app, container: root, relativePath: relativePath,
                           summary: GL("还原前快照（\(info.directoryName)）"), kind: "preRestore")
            }
            let attributes = exists
                ? try FileManager.default.attributesOfItem(atPath: target.path)
                : [FileAttributeKey.posixPermissions: 0o600]
            do {
                if (manifest["kind"] as? String) == "experimentAbsent" {
                    // 实验前该偏好文件不存在：还原即删除实验新建的文件。
                    if exists { try FileManager.default.removeItem(at: target) }
                    guard !FileManager.default.fileExists(atPath: target.path) else {
                        throw issue(GL("还原删除实验文件失败。"))
                    }
                } else {
                    try write(backupData, to: target, attributes: attributes)
                    guard try readFile(target, limit: Self.writeFileSizeLimit) == backupData else {
                        throw issue(GL("还原后的文件回读不一致。"))
                    }
                }
            } catch {
                let failure = error.localizedDescription
                do {
                    if let current {
                        try write(current, to: target, attributes: attributes)
                        guard try readFile(target, limit: Self.writeFileSizeLimit) == current else {
                            throw issue(GL("回滚回读不一致。"))
                        }
                    } else {
                        try FileManager.default.removeItem(at: target)
                    }
                } catch {
                    throw issue(failure + GL("。回滚未完成，备份仍在：\(directory.path)"))
                }
                throw issue(failure + GL("。已恢复还原前的文件。"))
            }
            GlassSandboxRecordDiagnostic(GL("探测还原 \(app.name) \(relativePath) ← \(info.directoryName)"))
            return GL("已还原最近备份（\(info.directoryName)）的 \(relativePath)，请重新打开 \(app.name)。")
        }
    }
}
