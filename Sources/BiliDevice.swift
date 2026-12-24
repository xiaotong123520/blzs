import Foundation
import Darwin

enum BiliDevice {
    static func isValid(_ value: String) -> Bool {
        value.range(of: "^iPhone[0-9]+,[0-9]+\\z", options: .regularExpression) != nil
    }

    static func currentModel() -> String? {
#if targetEnvironment(simulator)
        // 模拟器的 hw.machine 是 Mac 架构，调试时使用模拟设备标识。
        let value = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? ""
        return isValid(value) ? value : nil
#else
        // 读取运行本工具的设备硬件标识，与 B 站白名单的格式一致。
        var size = 0
        if sysctlbyname("hw.machine", nil, &size, nil, 0) == 0, size > 1, size <= 256 {
            var bytes = [UInt8](repeating: 0, count: size)
            let status = bytes.withUnsafeMutableBytes { sysctlbyname("hw.machine", $0.baseAddress, &size, nil, 0) }
            let value = String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
            if status == 0, isValid(value) { return value }
        }
        return nil
#endif
    }
}
