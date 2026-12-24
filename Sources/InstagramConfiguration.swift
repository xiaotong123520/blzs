import Foundation

func instagramIssue(_ message: String) -> NSError {
    NSError(domain: "InstagramGlass", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
}

// 只接收真机核对过的 MobileConfig 映射，表序号和字段偏移在每次操作时重新解析。
struct InstagramConfiguration {
    static let schema = "8767973142b5707a0c31028cde25d1dc"
    static let parameterIndex = 0x1394
    let data: Data
    let valueOffset: Int
    let value: Int64

    init(table: Data, map: Data) throws {
        guard let text = String(data: map, encoding: .utf8), map.count <= 8 * 1024 * 1024 else {
            throw instagramIssue(GL("Instagram 参数映射无法读取。"))
        }
        let lines = text.components(separatedBy: "\n")
        guard lines.first == "v2,\(Self.schema),5708" else {
            throw instagramIssue(GL("Instagram 灰度映射尚未适配，请保留当前配置并反馈版本。"))
        }
        var group = -1
        var matchedGroup = false
        var matches = 0
        for line in lines.dropFirst() where !line.isEmpty {
            let fields = line.components(separatedBy: ",")
            if fields[0] == "*" {
                group += 1
                matchedGroup = group == 0xb30 && fields.count == 3 && fields[2] == "1805e"
            } else if matchedGroup && line == ",,8,1394" {
                matches += 1
            }
        }
        guard group + 1 == 5708, matches == 1 else {
            throw instagramIssue(GL("Instagram 底栏参数映射不唯一或不兼容，未修改。"))
        }
        let reader = InstagramTableReader(data: table)
        guard table.count >= 16, table.count <= 16 * 1024 * 1024,
              Array(table.prefix(4)) == [0x3c, 0xf1, 0x01, 0x08],
              try reader.uint(4, 4) == UInt64(table.count) else {
            throw instagramIssue(GL("Instagram 配置表头或长度不兼容。"))
        }
        let root = 8 + Int(try reader.uint(8, 4))
        let distance = Int(Int32(bitPattern: UInt32(try reader.uint(root, 4))))
        let vtable = root - distance
        let vtableSize = Int(try reader.uint(vtable, 2))
        let objectSize = Int(try reader.uint(vtable + 2, 2))
        guard vtableSize >= 12, vtableSize % 2 == 0, objectSize >= 4 else {
            throw instagramIssue(GL("Instagram 配置表结构不兼容。"))
        }
        try reader.check(vtable, vtableSize)
        try reader.check(root, objectSize)
        func vector(_ field: Int, width: Int) throws -> (Int, Int) {
            guard 4 + field * 2 + 2 <= vtableSize else { throw instagramIssue(GL("Instagram 配置缺少目标字段。")) }
            let member = Int(try reader.uint(vtable + 4 + field * 2, 2))
            guard member >= 4, member <= objectSize - 4 else { throw instagramIssue(GL("Instagram 配置字段偏移无效。")) }
            let address = root + member
            let relative = Int(try reader.uint(address, 4))
            guard relative >= 4 else { throw instagramIssue(GL("Instagram 配置向量偏移无效。")) }
            let start = address + relative
            let count = Int(try reader.uint(start, 4))
            guard count <= table.count / width else { throw instagramIssue(GL("Instagram 配置向量长度无效。")) }
            try reader.check(start + 4, count * width)
            return (start + 4, count)
        }
        let identity = try vector(0, width: 1)
        guard identity.1 == 32,
              String(data: table.subdata(in: identity.0..<(identity.0 + identity.1)), encoding: .utf8) == Self.schema else {
            throw instagramIssue(GL("Instagram 配置表与参数映射不匹配，未修改。"))
        }
        let integers = try vector(3, width: 8)
        let metadata = try vector(4, width: 4)
        guard integers.1 == 7567, metadata.1 == integers.1, Self.parameterIndex < integers.1 else {
            throw instagramIssue(GL("Instagram 整数参数表不兼容，未修改。"))
        }
        let offset = integers.0 + Self.parameterIndex * 8
        let current = Int64(bitPattern: try reader.uint(offset, 8))
        guard (0...2).contains(current) else { throw instagramIssue(GL("Instagram 底栏样式值未知，未修改。")) }
        data = table
        valueOffset = offset
        value = current
    }

    func setting(_ value: Int64) throws -> Data {
        guard (0...2).contains(value) else { throw instagramIssue(GL("Instagram 底栏样式值无效。")) }
        var result = data
        var bits = UInt64(bitPattern: value)
        for index in 0..<8 {
            result[valueOffset + index] = UInt8(bits & 0xff)
            bits >>= 8
        }
        return result
    }
}

private struct InstagramTableReader {
    let data: Data
    func check(_ offset: Int, _ count: Int) throws {
        guard offset >= 0, count >= 0, offset <= data.count, count <= data.count - offset else {
            throw instagramIssue(GL("Instagram 配置表截断或偏移越界，未修改。"))
        }
    }
    func uint(_ offset: Int, _ width: Int) throws -> UInt64 {
        try check(offset, width)
        return (0..<width).reduce(UInt64(0)) { $0 | UInt64(data[offset + $1]) << ($1 * 8) }
    }
}
