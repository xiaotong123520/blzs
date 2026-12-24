import Foundation

func facebookIssue(_ message: String) -> NSError {
    NSError(domain: "FacebookGlass", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
}

// 仅管理稳定组 80843 的参数 0 和 139，保留其他组及同组其他参数。
struct FacebookOverrides {
    static let key = "80843:fbios_navigation_floating_tab_bar"
    static let names = [0: "enable_floating_tab_bar_infra", 139: "use_native_tab_bar"]
    let data: Data?
    private let object: [String: Any]
    private let groupKey: String?
    private let lines: [String]
    private let positions: [Int: Int]
    let values: [Int: Bool]
    var enabled: Bool { values[0] == true && values[139] == true }
    var status: String {
        if enabled { return GL("已设置系统原生底栏覆盖") }
        if values.isEmpty { return GL("未设置本地覆盖，跟随 Facebook 灰度") }
        if values[0] == false && values[139] == false { return GL("已设置关闭覆盖") }
        if values[0] == true && values[139] == false { return GL("已有自定义浮动底栏覆盖") }
        return GL("已有部分底栏覆盖")
    }

    init(data: Data?) throws {
        let decoded: [String: Any]
        if let data {
            guard !data.isEmpty, data.count <= 16 * 1024 * 1024,
                  let value = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw facebookIssue(GL("Facebook 本地覆盖文件结构不兼容，未修改。"))
            }
            decoded = value
        } else { decoded = [:] }
        let keys = decoded.keys.filter { $0 == "80843" || $0.hasPrefix("80843:") }
        guard keys.count <= 1 else { throw facebookIssue(GL("Facebook 本地覆盖包含重复底栏实验组，未修改。")) }
        let key = keys.first
        var entries: [String] = []
        if let key {
            guard let list = decoded[key] as? [String] else { throw facebookIssue(GL("Facebook 底栏覆盖参数列表不兼容。")) }
            entries = list
        }
        var positions: [Int: Int] = [:]
        var values: [Int: Bool] = [:]
        for (index, line) in entries.enumerated() {
            guard let id = Self.parameter(line), Self.names[id] != nil else { continue }
            guard positions[id] == nil else { throw facebookIssue(GL("Facebook 本地覆盖包含重复参数 \(id)，未修改。")) }
            let parts = line.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard parts.count == 3, ["true", "false", "0", "1"].contains(parts[2]) else {
                throw facebookIssue(GL("Facebook 底栏参数 \(id) 的覆盖值未知，未修改。"))
            }
            positions[id] = index
            values[id] = parts[2] == "true" || parts[2] == "1"
        }
        self.data = data
        object = decoded
        groupKey = key
        lines = entries
        self.positions = positions
        self.values = values
    }

    func setting(_ enabled: Bool) throws -> Data {
        if values[0] == enabled, values[139] == enabled, let data { return data }
        var result = object, entries = lines
        for id in [0, 139] {
            let line = "\(id): \(Self.names[id]!): \(enabled ? "true" : "false")"
            if let index = positions[id] { entries[index] = line } else { entries.append(line) }
        }
        result[groupKey ?? Self.key] = entries
        return try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
    }

    func restoring(_ original: FacebookOverrides) throws -> Data? {
        var result = object
        var entries = lines.enumerated().filter { !positions.values.contains($0.offset) }.map(\.element)
        for (_, index) in original.positions.sorted(by: { $0.value < $1.value }) {
            entries.insert(original.lines[index], at: min(index, entries.count))
        }
        let key = groupKey ?? original.groupKey ?? Self.key
        if entries.isEmpty && original.groupKey == nil { result.removeValue(forKey: key) }
        else { result[key] = entries }
        if NSDictionary(dictionary: result).isEqual(to: original.object) { return original.data }
        if result.isEmpty && original.data == nil { return nil }
        if NSDictionary(dictionary: result).isEqual(to: object) { return data }
        return try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
    }

    private static func parameter(_ line: String) -> Int? {
        Int(line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)[0].trimmingCharacters(in: .whitespaces))
    }
}

// 校验 Facebook 的 adminMc 映射，参数序号按十六进制增量解码。
enum FacebookMapping {
    static func validate(_ data: Data) throws {
        guard data.count <= 16 * 1024 * 1024, let text = String(data: data, encoding: .utf8),
              text.hasPrefix("v2,") else { throw facebookIssue(GL("Facebook adminMc 参数映射格式不兼容。")) }
        let groups = text.components(separatedBy: "*").dropFirst().filter { group in
            let header = group.components(separatedBy: "\n")[0].components(separatedBy: ",")
            return header.count == 3 && Int(header[2], radix: 16) == 80843
        }
        guard groups.count == 1, let group = groups.first else { throw facebookIssue(GL("Facebook 映射中未唯一找到底栏实验组 80843。")) }
        let rows = group.components(separatedBy: "\n")
        guard rows[0].hasPrefix("fbios_navigation_floating_tab_bar,") else {
            throw facebookIssue(GL("Facebook 底栏实验组名称不匹配。"))
        }
        var id = -1, found: [Int: String] = [:]
        for row in rows.dropFirst() where !row.isEmpty {
            let fields = row.components(separatedBy: ",")
            guard fields.count >= 2, let delta = fields[1].isEmpty ? 1 : Int(fields[1], radix: 16),
                  delta > 0, delta <= 65535, id <= 65535 - delta else {
                throw facebookIssue(GL("Facebook 底栏参数增量映射不兼容。"))
            }
            id += delta
            if FacebookOverrides.names[id] != nil { found[id] = fields[0] }
        }
        guard found == FacebookOverrides.names else { throw facebookIssue(GL("Facebook 底栏参数编号或名称已变更，未修改。")) }
    }
}
