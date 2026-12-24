import Foundation
import Darwin

enum DiagnosticApp: String, CaseIterable, Sendable {
    case qq, bili, biliInternational, tikTok, instagram, facebook, messenger, weChat, x, jd, weibo, taobao
    var bundleID: String {
        switch self {
        case .qq: return "com.tencent.mqq"
        case .bili: return "tv.danmaku.bilianime"
        case .biliInternational: return "com.bilibili.inter"
        case .tikTok: return "com.zhiliaoapp.musically"
        case .instagram: return "com.burbn.instagram"
        case .facebook: return "com.facebook.Facebook"
        case .messenger: return "com.facebook.Messenger"
        case .weChat: return "com.tencent.xin"
        case .x: return "com.atebits.Tweetie2"
        case .jd: return "com.360buy.jdmobile"
        case .weibo: return "com.sina.weibo"
        case .taobao: return "com.taobao.taobao4iphone"
        }
    }
    var title: String {
        switch self {
        case .qq: return "QQ"
        case .bili: return "Bilibili"
        case .biliInternational: return "bilibili International"
        case .tikTok: return "TikTok"
        case .instagram: return "Instagram"
        case .facebook: return "Facebook"
        case .messenger: return "Messenger"
        case .weChat: return "WeChat"
        case .x: return "X"
        case .jd: return "JD.com"
        case .weibo: return "Weibo"
        case .taobao: return "Taobao"
        }
    }

}

struct DiagnosticRequest: Sendable, Identifiable {
    let id = UUID()
    let app: DiagnosticApp
    var selectedAccount = ""
    var operationLog = ""
    var includeSamples = false
}

struct DiagnosticExport: Sendable {
    let url: URL
    let sampleCount: Int
    let issueCount: Int
}

enum DiagnosticSampleOrigin: String, Sendable {
    case none
    case liveTargetContainer = "live_target_container"
    case exportedCopy = "user_selected_exported_copy"
}

/// 在一次导出期间持有跨应用沙盒访问令牌；收集结束后自动释放。
final class DiagnosticSampleLease {
    let directory: URL
    let preferredSubdirectories: [String]
    let source: DiagnosticSampleOrigin
    private let releaseAccess: () -> Void

    init(directory: URL, preferredSubdirectories: [String] = [], source: DiagnosticSampleOrigin = .liveTargetContainer,
         releaseAccess: @escaping () -> Void) {
        self.directory = directory
        self.preferredSubdirectories = preferredSubdirectories
        self.source = source
        self.releaseAccess = releaseAccess
    }

    deinit { releaseAccess() }
}

enum DiagnosticRedactor {
    static func text(_ input: String) -> String {
        var result = String(input.prefix(256 * 1024))
        for (pattern, replacement) in [
            (#"(?i)[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}"#, "<container>"),
            (#"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#, "<email>"),
            (#"(?i)((?:(?:[a-z0-9_-]*(?:token|secret|password|passwd|cookie|credential|signature))|authorization|session(?:[_-]?id|key)?|api[_-]?key|access[_-]?key|private[_-]?key|pass_ticket|openid|unionid|skey|pskey|pwd|uin)\s*[:=]\s*)[^\r\n]+"#, "$1<redacted>"),
            (#"(?<![A-Za-z0-9])[0-9]{7,}(?![A-Za-z0-9])"#, "<account>"),
            (#"(?i)(WechatPrivate/)[^/\s]+"#, "$1<account>"),
            (#"(?i)(/Users/)[^/\s]+"#, "$1<user>"),
            (#"(?i)([A-Z]:\\Users\\)[^\\\s]+"#, "$1<user>")
        ] {
            result = result.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        return result
    }
}

/// 将底层错误归类为可测试、可本地化的用户提示，避免把内部错误码直接展示给用户。
enum DiagnosticExportProblem: Equatable, Sendable {
    case cancelled
    case access
    case sizeLimit
    case storage
    case failed

    var messageKey: String {
        switch self {
        case .cancelled: return "已取消导出，未生成新的诊断包。"
        case .access: return "无法访问所选配置文件夹，请重新选择后再试。"
        case .sizeLimit: return "诊断包或配置样本超过大小限制，请减少选中的配置后重试。"
        case .storage: return "设备存储空间不足，无法生成诊断包。请清理空间后重试。"
        case .failed: return "导出失败，请重试。"
        }
    }

    static func classify(_ error: Error, fallback: DiagnosticExportProblem = .failed) -> DiagnosticExportProblem {
        if error is CancellationError { return .cancelled }
        if let failure = error as? DiagnosticFailure {
            switch failure.code {
            case "file_type_or_size_limit", "sample_budget_exceeded", "archive_size_limit", "archive_entry_limit", "directory_entry_limit":
                return .sizeLimit
            default:
                if ["root_unavailable", "file_unavailable", "directory_unavailable", "descriptor_unavailable", "invalid_relative_path", "invalid_archive_name", "not_regular_file"].contains(where: failure.code.hasPrefix) {
                    return .access
                }
            }
        }
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain {
            if nsError.code == CocoaError.Code.userCancelled.rawValue { return .cancelled }
            if nsError.code == CocoaError.Code.fileWriteOutOfSpace.rawValue || nsError.code == CocoaError.Code.fileWriteVolumeReadOnly.rawValue {
                return .storage
            }
            let accessCodes = [CocoaError.Code.fileReadNoPermission.rawValue, CocoaError.Code.fileReadNoSuchFile.rawValue]
            if accessCodes.contains(nsError.code) { return .access }
        }
        if nsError.domain == NSPOSIXErrorDomain {
            let code = Int32(nsError.code)
            if code == ENOSPC || code == EROFS { return .storage }
            if code == EACCES || code == EPERM || code == ENOENT || code == ENOTDIR { return .access }
        }
        return fallback
    }
}
