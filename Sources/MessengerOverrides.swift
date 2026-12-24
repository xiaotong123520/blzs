import Foundation

func messengerIssue(_ message: String) -> NSError {
    NSError(domain: "MessengerGlass", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
}

// 仅合并组 102680 的参数 176，恢复时保留其他实验。
struct MessengerOverrides {
    static let key = "102680:mios_liquid_glass"
    static let names = [176: "floating_tab_bar_interactions"]
    let data: Data?
    private let object: [String: Any]
    private let groupKey: String?
    private let lines: [String]
    private let positions: [Int: Int]
    let values: [Int: Bool]
    var enabled: Bool { values[176] == true }
    var status: String {
        if enabled { return GL("已设置浮动底栏交互覆盖") }
        if values.isEmpty { return GL("未设置本地覆盖，跟随 Messenger 灰度") }
        if values[176] == false { return GL("已设置关闭覆盖") }

        return GL("已有部分底栏覆盖")
    }

    init(data: Data?) throws {
        let decoded: [String: Any]
        if let data {
            guard !data.isEmpty, data.count <= 16 * 1024 * 1024,
                  let value = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw messengerIssue(GL("Messenger 本地覆盖文件结构不兼容，未修改。"))
            }
            decoded = value
        } else { decoded = [:] }
        let keys = decoded.keys.filter { $0 == "102680" || $0.hasPrefix("102680:") }
        guard keys.count <= 1 else { throw messengerIssue(GL("Messenger 本地覆盖包含重复底栏实验组，未修改。")) }
        let key = keys.first
        var entries: [String] = []
        if let key {
            guard let list = decoded[key] as? [String] else { throw messengerIssue(GL("Messenger 底栏覆盖参数列表不兼容。")) }
            entries = list
        }
        var positions: [Int: Int] = [:]
        var values: [Int: Bool] = [:]
        for (index, line) in entries.enumerated() {
            guard let id = Self.parameter(line), Self.names[id] != nil else { continue }
            guard positions[id] == nil else { throw messengerIssue(GL("Messenger 本地覆盖包含重复参数 \(id)，未修改。")) }
            let parts = line.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard parts.count == 3, parts[1] == Self.names[id], ["true", "false", "0", "1"].contains(parts[2]) else {
                throw messengerIssue(GL("Messenger 底栏参数 \(id) 的覆盖值未知，未修改。"))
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
        if values[176] == enabled, let data { return data }
        var result = object, entries = lines
        for id in [176] {
            let line = "\(id): \(Self.names[id]!): \(enabled ? "true" : "false")"
            if let index = positions[id] { entries[index] = line } else { entries.append(line) }
        }
        result[groupKey ?? Self.key] = entries
        return try JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted, .sortedKeys])
    }

    func restoring(_ original: MessengerOverrides) throws -> Data? {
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
