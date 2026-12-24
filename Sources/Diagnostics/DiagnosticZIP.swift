import Foundation
import zlib

struct DiagnosticEntry: Sendable {
    let name: String
    let data: Data
}

/// 使用标准 ZIP 的存储模式，避免为诊断导出引入额外第三方依赖。
enum DiagnosticZIP {
    static func write(_ entries: [DiagnosticEntry], to destination: URL) throws {
        var output = Data(), central = Data()
        var names = Set<String>()
        guard entries.count <= 256 else { throw DiagnosticFailure(code: "archive_entry_limit") }
        for entry in entries {
            try Task.checkCancellation()
            let parts = entry.name.components(separatedBy: "/")
            guard !entry.name.hasPrefix("/"), !entry.name.contains("\\"), !entry.name.contains("\0"),
                  parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }), names.insert(entry.name).inserted else {
                throw DiagnosticFailure(code: "invalid_archive_name")
            }
            let name = Data(entry.name.utf8)
            guard name.count < 65536, entry.data.count <= 32 * 1024 * 1024,
                  output.count + entry.data.count < 40 * 1024 * 1024 else { throw DiagnosticFailure(code: "archive_size_limit") }
            let offset = UInt32(output.count), length = UInt32(entry.data.count)
            let checksum = entry.data.withUnsafeBytes { UInt32(crc32(0, $0.bindMemory(to: Bytef.self).baseAddress, uInt($0.count))) }
            output.u32(0x04034b50); output.u16(20); output.u16(0x800); output.u16(0)
            output.u16(0); output.u16(0x21); output.u32(checksum); output.u32(length); output.u32(length)
            output.u16(UInt16(name.count)); output.u16(0); output.append(name); output.append(entry.data)
            central.u32(0x02014b50); central.u16(20); central.u16(20); central.u16(0x800); central.u16(0)
            central.u16(0); central.u16(0x21); central.u32(checksum); central.u32(length); central.u32(length)
            central.u16(UInt16(name.count)); central.u16(0); central.u16(0); central.u16(0); central.u16(0)
            central.u32(0); central.u32(offset); central.append(name)
        }
        let centralOffset = UInt32(output.count)
        output.append(central)
        output.u32(0x06054b50); output.u16(0); output.u16(0)
        output.u16(UInt16(entries.count)); output.u16(UInt16(entries.count)); output.u32(UInt32(central.count)); output.u32(centralOffset); output.u16(0)
        try output.write(to: destination, options: .atomic)
    }
}

private extension Data {
    mutating func u16(_ value: UInt16) { append(UInt8(truncatingIfNeeded: value)); append(UInt8(truncatingIfNeeded: value >> 8)) }
    mutating func u32(_ value: UInt32) { u16(UInt16(truncatingIfNeeded: value)); u16(UInt16(truncatingIfNeeded: value >> 16)) }
}
