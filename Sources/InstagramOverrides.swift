import Foundation

enum InstagramGlassStyle: Int64, CaseIterable, Identifiable, Sendable {
    case native = 2
    case instagram = 1
    var id: Int64 { rawValue }
    var title: String { self == .native ? GL("系统原生 · 样式 2") : GL("Instagram · 样式 1") }
}

// 本地覆盖只管理稳定组 98398 下的参数 1，其他组和同组其他参数保持原值。
struct InstagramOverrides {
    static let key = "98398:ig_ios_igds_lucent_m1"
    let data: Data?
    private let object: [String: Any]
    private let groupKey: String?
    private let lines: [String]
    private let positions: [Int]
    let value: Int64?

    init(data: Data?) throws {
        let object: [String: Any]
        if let data {
            guard !data.isEmpty, data.count <= 16 * 1024 * 1024,
                  let decoded = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw instagramIssue(GL("Instagram 本地覆盖文件结构不兼容，未修改。"))
            }
            object = decoded
        } else { object = [:] }
        let keys = object.keys.filter { $0 == "98398" || $0.hasPrefix("98398:") }
        guard keys.count <= 1 else { throw instagramIssue(GL("Instagram 本地覆盖包含重复的底栏实验组，未修改。")) }
        let key = keys.first
        let lines: [String]
        if let key {
            guard let entries = object[key] as? [String] else { throw instagramIssue(GL("Instagram 底栏覆盖参数列表不兼容。")) }
            lines = entries
        } else { lines = [] }
        let positions = lines.indices.filter { Self.parameter(lines[$0]) == 1 }
        guard positions.count <= 1 else { throw instagramIssue(GL("Instagram 本地覆盖包含重复的底栏参数，未修改。")) }
        var value: Int64?
        if let position = positions.first {
            let parts = lines[position].components(separatedBy: ": ")
            guard parts.count == 3, let number = Int64(parts[2]), (0...2).contains(number) else {
                throw instagramIssue(GL("Instagram 本地底栏覆盖值未知，未修改。"))
            }
            value = number
        }
        self.data = data
        self.object = object
        groupKey = key
        self.lines = lines
        self.positions = positions
        self.value = value
    }

    func setting(_ value: Int64) throws -> Data {
        guard (0...2).contains(value) else { throw instagramIssue(GL("Instagram 底栏样式值无效。")) }
        if self.value == value, let data { return data }
        var result = object
        var entries = lines
        let line = "1: tab_bar_style: \(value)"
        if let position = positions.first { entries[position] = line } else { entries.append(line) }
        result[groupKey ?? Self.key] = entries
        return try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
    }

    func restoring(_ original: InstagramOverrides) throws -> Data? {
        var result = object
        var entries = lines.enumerated().filter { !positions.contains($0.offset) }.map(\.element)
        for position in original.positions {
            entries.insert(original.lines[position], at: min(position, entries.count))
        }
        let key = groupKey ?? original.groupKey ?? Self.key
        if entries.isEmpty && original.groupKey == nil { result.removeValue(forKey: key) }
        else if !entries.isEmpty || original.groupKey != nil { result[key] = entries }
        // 完整内容相同时恢复原始字节，其他灰度有新值时只合并目标参数。
        if NSDictionary(dictionary: result).isEqual(to: original.object) { return original.data }
        if result.isEmpty && original.data == nil { return nil }
        if NSDictionary(dictionary: result).isEqual(to: object) { return data }
        return try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
    }

    private static func parameter(_ line: String) -> Int? {
        guard let delimiter = line.range(of: ": ") else { return nil }
        return Int(line[..<delimiter.lowerBound])
    }
}
