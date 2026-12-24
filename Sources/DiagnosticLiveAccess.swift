import Foundation

/// 诊断样本的实机只读来源：复用助手现有的跨应用访问层定位目标容器并持有授权。
/// 不新增业务写入路径，也不要求用户先通过 WQ Files 导出副本。
enum DiagnosticLiveAccess {
    static func lease(for app: DiagnosticApp, selectedAccount: String) throws -> DiagnosticSampleLease {
        try Task.checkCancellation()
        switch app {
        case .instagram:
            return try sharedGroupLease(root: try InstagramGlassStore().discover())
        case .facebook:
            return try sharedGroupLease(root: try FacebookGlassStore().discover())
        case .messenger:
            return try sharedGroupLease(root: try MessengerGlassStore().discover())
        case .weChat:
            return try weChatLease(selectedAccount: selectedAccount)
        default:
            return try appDataLease(bundleID: app.bundleID)
        }
    }

    private static func appDataLease(bundleID: String) throws -> DiagnosticSampleLease {
        var discovery: NSString?
        guard let root = GlassDataContainerForBundleIdentifier(bundleID, &discovery) else {
            throw DiagnosticFailure(code: "live_target_container_unavailable")
        }
        try Task.checkCancellation()
        var method: NSString?
        let token = WCGrantAccess(root, &method)
        guard token >= 0 else { throw DiagnosticFailure(code: "live_access_unavailable") }
        return DiagnosticSampleLease(directory: URL(fileURLWithPath: root), releaseAccess: { WCReleaseAccess(token) })
    }

    private static func sharedGroupLease(root: String) throws -> DiagnosticSampleLease {
        try Task.checkCancellation()
        // 与业务读取保持一致：共享 App Group 需要从父目录取得扩展，才能打开具体容器。
        let parent = (root as NSString).deletingLastPathComponent
        var method: NSString?
        let token = WCGrantAccess(parent, &method)
        guard token >= 0 else { throw DiagnosticFailure(code: "live_access_unavailable") }
        return DiagnosticSampleLease(directory: URL(fileURLWithPath: root), releaseAccess: { WCReleaseAccess(token) })
    }

    private static func weChatLease(selectedAccount: String) throws -> DiagnosticSampleLease {
        var discovery: NSString?
        guard let container = GlassDataContainerForBundleIdentifier("com.tencent.xin", &discovery) else {
            throw DiagnosticFailure(code: "live_target_container_unavailable")
        }
        let root = canonicalPath(container)
        let prefix = root.hasSuffix("/") ? root : root + "/"

        if !selectedAccount.isEmpty {
            let selected = canonicalPath(selectedAccount)
            if selected.hasPrefix(prefix) {
                let relative = String(selected.dropFirst(prefix.count))
                if isSafeRelative(relative) { return try weChatLease(root: root, relative: relative) }
            }
        }

        try Task.checkCancellation()
        // 与微信模块的账号发现完全一致；独立设置入口没有当前模块选择时用它定位第一个账号缓存。
        var scanDiagnostic: NSString?
        let directories = WCExptDirectories(&scanDiagnostic)
        try Task.checkCancellation()
        guard let first = directories.first else { throw DiagnosticFailure(code: "live_wechat_cache_not_found") }
        let selected = canonicalPath(first)
        guard selected.hasPrefix(prefix) else { throw DiagnosticFailure(code: "live_wechat_cache_not_found") }
        return try weChatLease(root: root, relative: String(selected.dropFirst(prefix.count)))
    }

    private static func weChatLease(root: String, relative: String) throws -> DiagnosticSampleLease {
        var method: NSString?
        let token = WCGrantAccess(root, &method)
        guard token >= 0 else { throw DiagnosticFailure(code: "live_access_unavailable") }
        return DiagnosticSampleLease(directory: URL(fileURLWithPath: root), preferredSubdirectories: [relative],
                                     releaseAccess: { WCReleaseAccess(token) })
    }

    private static func canonicalPath(_ path: String) -> String {
        var value = (path as NSString).standardizingPath
        if value.hasPrefix("/var/") { value = "/private" + value }
        return value
    }

    private static func isSafeRelative(_ path: String) -> Bool {
        !path.isEmpty && !path.hasPrefix("/") && !path.contains("\0") &&
        path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy {
            !$0.isEmpty && $0 != "." && $0 != ".."
        }
    }
}
