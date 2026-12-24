import Foundation

@main
struct MessengerTests {
    static func main() throws {
        var checks = 0
        func check(_ ok: Bool, _ name: String) { precondition(ok, name); checks += 1 }
        func reject(_ body: () throws -> Void) { do { try body(); preconditionFailure("应拒绝") } catch { checks += 1 } }
        func json(_ o: [String: Any]) throws -> Data { try JSONSerialization.data(withJSONObject: o, options: .sortedKeys) }
        let key = MessengerOverrides.key
        let original = try json([key: ["176: floating_tab_bar_interactions: false", "200: unrelated: true"], "999:other": ["1: keep: true"]])
        let initial = try MessengerOverrides(data: original)
        let on = try MessengerOverrides(data: initial.setting(true))
        check(on.enabled, "开启")
        check(try on.setting(true) == on.data, "幂等")
        check(try on.restoring(initial) == original, "原始字节恢复")
        var updated = try JSONSerialization.jsonObject(with: on.data!) as! [String: Any]
        updated["999:other"] = ["1: keep: false"]
        updated[key] = ["176: floating_tab_bar_interactions: true", "200: unrelated: false"]
        let restored = try MessengerOverrides(data: MessengerOverrides(data: json(updated)).restoring(initial))
        check(!restored.enabled, "目标原值")
        let object = try JSONSerialization.jsonObject(with: restored.data!) as! [String: Any]
        check(object["999:other"] as? [String] == ["1: keep: false"], "保留其他组新值")
        check((object[key] as! [String]).contains("200: unrelated: false"), "保留同组其他参数")
        reject { _ = try MessengerOverrides(data: json([key: ["176: wrong_name: true"]])) }
        reject { _ = try MessengerOverrides(data: json([key: ["176: floating_tab_bar_interactions: true", "176: floating_tab_bar_interactions: false"]])) }
        reject { _ = try MessengerOverrides(data: json([key: [], "102680": []])) }
        reject { _ = try MessengerOverrides(data: Data("[]".utf8)) }
        let fs = FileManager.default
        let temp = fs.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? fs.removeItem(at: temp) }
        let parent = temp.appendingPathComponent("groups")
        let root = parent.appendingPathComponent(UUID().uuidString)
        try fs.createDirectory(at: root.appendingPathComponent("mobileconfig"), withIntermediateDirectories: true)
        let metadata = root.appendingPathComponent(".com.apple.mobile_container_manager.metadata.plist")
        try PropertyListSerialization.data(fromPropertyList: ["MCMMetadataIdentifier": MessengerGlassStore.group], format: .binary, options: 0).write(to: metadata)
        var store = MessengerGlassStore(backupRoot: temp.appendingPathComponent("backup")); store.fixtureRoot = root.path; store.fixtureParent = parent.path
        let target = root.appendingPathComponent(MessengerGlassStore.overridePath)
        check(try store.discover() == root.path, "按标识发现，不要求账号目录")
        check(!(try store.inspect(container: root.path)).enabled && !fs.fileExists(atPath: store.backupRoot.path), "检测只读")
        _ = try store.change(container: root.path, operation: .setEnabled(true))
        check((try store.inspect(container: root.path)).enabled, "实际文件开启")
        _ = try store.change(container: root.path, operation: .setEnabled(false))
        check(!(try store.inspect(container: root.path)).enabled, "实际文件关闭")
        _ = try store.change(container: root.path, operation: .restore)
        check(!fs.fileExists(atPath: target.path), "首次无文件恢复删除")
        var failing = store; failing.failAfterWrite = true
        reject { _ = try failing.change(container: root.path, operation: .setEnabled(true)) }
        check(!fs.fileExists(atPath: target.path), "写后失败回滚")
        let changed = try json(["100:other": ["1: value: true"]])
        var racing = store; racing.beforeWrite = { try changed.write(to: target) }
        reject { _ = try racing.change(container: root.path, operation: .setEnabled(true)) }
        check(try Data(contentsOf: target) == changed, "保留并发写入")
        try fs.removeItem(at: target)
        try fs.createSymbolicLink(at: target, withDestinationURL: metadata)
        reject { _ = try store.change(container: root.path, operation: .setEnabled(true)) }
        try fs.removeItem(at: target)
        try PropertyListSerialization.data(fromPropertyList: ["MCMMetadataIdentifier": "group.other"], format: .binary, options: 0).write(to: metadata)
        reject { _ = try store.inspect(container: root.path) }
        print("MessengerTests: \(checks) checks passed")
    }
}
