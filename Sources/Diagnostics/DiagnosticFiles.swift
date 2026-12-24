import Foundation
import Darwin

struct DiagnosticFailure: LocalizedError {
    let code: String
    var errorDescription: String? { code }
}

/// 逐级打开相对路径，拒绝符号链接、特殊文件和越界读取。
final class DiagnosticFileReader {
    let root: URL
    private let rootFD: Int32
    init(root: URL) throws {
        self.root = root
        rootFD = open(root.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard rootFD >= 0 else { throw DiagnosticFailure(code: "root_unavailable_\(errno)") }
    }
    deinit { close(rootFD) }

    private func descriptor(_ relative: String, directory: Bool = false) throws -> Int32 {
        if relative.isEmpty && directory {
            let duplicate = dup(rootFD)
            guard duplicate >= 0 else { throw DiagnosticFailure(code: "descriptor_unavailable") }
            return duplicate
        }
        let parts = relative.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard !relative.hasPrefix("/"), !parts.isEmpty,
              parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("\0") }) else {
            throw DiagnosticFailure(code: "invalid_relative_path")
        }
        var current = dup(rootFD)
        guard current >= 0 else { throw DiagnosticFailure(code: "descriptor_unavailable") }
        for (index, part) in parts.enumerated() {
            let flags = O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK | ((directory || index < parts.count - 1) ? O_DIRECTORY : 0)
            let next = openat(current, part, flags)
            let failure = errno
            close(current)
            guard next >= 0 else { throw DiagnosticFailure(code: "file_unavailable_\(failure)") }
            current = next
        }
        return current
    }
    func size(_ relative: String) throws -> Int {
        let fd = try descriptor(relative)
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size >= 0 else {
            throw DiagnosticFailure(code: "not_regular_file")
        }
        return Int(info.st_size)
    }
    func read(_ relative: String, limit: Int = 16 * 1024 * 1024) throws -> Data {
        let fd = try descriptor(relative)
        defer { close(fd) }
        var before = stat()
        guard fstat(fd, &before) == 0, before.st_mode & S_IFMT == S_IFREG,
              before.st_size >= 0, before.st_size <= limit else { throw DiagnosticFailure(code: "file_type_or_size_limit") }
        var result = Data(count: Int(before.st_size))
        try result.withUnsafeMutableBytes { buffer in
            var offset = 0
            while offset < buffer.count {
                try Task.checkCancellation()
                let amount = Darwin.read(fd, buffer.baseAddress!.advanced(by: offset), buffer.count - offset)
                if amount < 0 && errno == EINTR { continue }
                guard amount > 0 else { throw DiagnosticFailure(code: "file_changed_during_read") }
                offset += amount
            }
        }
        var after = stat()
        guard fstat(fd, &after) == 0, before.st_size == after.st_size,
              before.st_mtimespec.tv_sec == after.st_mtimespec.tv_sec,
              before.st_mtimespec.tv_nsec == after.st_mtimespec.tv_nsec,
              before.st_ctimespec.tv_sec == after.st_ctimespec.tv_sec,
              before.st_ctimespec.tv_nsec == after.st_ctimespec.tv_nsec else {
            throw DiagnosticFailure(code: "file_changed_during_read")
        }
        return result
    }
    func list(_ relative: String, limit: Int = 512) throws -> [String] {
        let fd = try descriptor(relative, directory: true)
        guard let directory = fdopendir(fd) else { close(fd); throw DiagnosticFailure(code: "directory_unavailable") }
        defer { closedir(directory) }
        var names: [String] = []
        while let entry = readdir(directory) {
            try Task.checkCancellation()
            var value = entry.pointee.d_name
            let name = withUnsafePointer(to: &value) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXNAMLEN) + 1) { String(cString: $0) }
            }
            if name == "." || name == ".." { continue }
            guard names.count < limit else { throw DiagnosticFailure(code: "directory_entry_limit") }
            names.append(name)
        }
        return names.sorted()
    }
}
