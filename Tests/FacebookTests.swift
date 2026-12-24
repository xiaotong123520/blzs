import Foundation
import Darwin

private func expect(_ value: @autoclosure () throws -> Bool, _ message: String) throws {
    if try !value() { throw facebookIssue("测试失败，" + message) }
}
private func rejects(_ message: String, _ body: () throws -> Void) throws {
    do { try body() } catch { return }
    throw facebookIssue("预期拒绝，" + message)
}
private func json(_ object: [String: Any]) throws -> Data {
    try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
}
private func object(_ data: Data) throws -> NSDictionary {
    try JSONSerialization.jsonObject(with: data) as! NSDictionary
}

@main
struct FacebookTests {
    static func main() throws {
        let sample = Data("v2,test,1\n*fbios_navigation_floating_tab_bar,-1,13bcb\nenable_floating_tab_bar_infra,,24\nuse_native_tab_bar,8b\n".utf8)
        let map = CommandLine.arguments.count > 1 ? try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])) : sample
        try FacebookMapping.validate(map)
        try rejects("错误映射") {
            try FacebookMapping.validate(Data(String(decoding: map, as: UTF8.self).replacingOccurrences(of: "use_native_tab_bar,", with: "other_parameter,").utf8))
        }
        let key = FacebookOverrides.key
        let original = try json([key: ["0: enable_floating_tab_bar_infra: false", "127: enable_darker_pill_background: true"],
                                 "999:unrelated": ["1: other: true"]])
        let overrides = try FacebookOverrides(data: original)
        let enabled = try FacebookOverrides(data: overrides.setting(true))
        try expect(enabled.enabled, "两项均开启")
        let enabledObject = try object(enabled.data!)
        try expect(enabledObject["999:unrelated"] as? [String] == ["1: other: true"], "保留其他组")
        try expect((enabledObject[key] as! [String]).contains("127: enable_darker_pill_background: true"), "保留同组其他项")
        try expect(enabled.setting(true) == enabled.data, "重复开启不写入")
        try expect(enabled.restoring(overrides) == original, "恢复原始字节")
        var refreshed = try JSONSerialization.jsonObject(with: enabled.data!) as! [String: Any]
        refreshed["999:unrelated"] = ["1: other: false"]
        refreshed[key] = (refreshed[key] as! [String]).filter { !$0.hasPrefix("127:") } + ["127: enable_darker_pill_background: false"]
        let restored = try FacebookOverrides(data: json(refreshed)).restoring(overrides)!
        let result = try object(restored)
        try expect(result["999:unrelated"] as? [String] == ["1: other: false"], "恢复保留其他组新值")
        try expect((result[key] as! [String]).contains("127: enable_darker_pill_background: false"), "恢复保留同组新值")
        try expect(FacebookOverrides(data: restored).values == [0: false], "恢复目标原值并删除原先缺失项")
        let absent = try FacebookOverrides(data: nil)
        try expect(FacebookOverrides(data: absent.setting(true)).restoring(absent) == nil, "恢复原先无文件")
        try rejects("重复组") { _ = try FacebookOverrides(data: json(["80843": [], key: []])) }
        try rejects("重复参数") { _ = try FacebookOverrides(data: json([key: ["0: a: true", "0: a: false"]])) }
        try rejects("未知值") { _ = try FacebookOverrides(data: json([key: ["139: a: banana"]])) }
        try rejects("非对象") { _ = try FacebookOverrides(data: Data("[]".utf8)) }

        let fm = FileManager.default
        let temp = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("facebook-tests-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: temp) }
        let parent = temp.appendingPathComponent("groups")
        let container = parent.appendingPathComponent(UUID().uuidString)
        let config = container.appendingPathComponent("mobileconfig/123456.data")
        let backup = temp.appendingPathComponent("backups")
        try fm.createDirectory(at: config, withIntermediateDirectories: true)
        let mapURL = config.appendingPathComponent("params_map_kMobileConfigAdminId.txt")
        try map.write(to: mapURL)
        let metadata = container.appendingPathComponent(".com.apple.mobile_container_manager.metadata.plist")
        func identity(_ name: String) throws {
            try PropertyListSerialization.data(fromPropertyList: ["MCMMetadataIdentifier": name], format: .binary, options: 0).write(to: metadata)
        }
        try identity(FacebookGlassStore.group)
        let main = config.appendingPathComponent("42.mctable")
        let mainBytes = Data([1, 2, 3, 4])
        try mainBytes.write(to: main)
        try Data("42".utf8).write(to: config.appendingPathComponent("latest.idx"))
        var store = FacebookGlassStore(backupRoot: backup)
        store.fixtureRoot = container.path
        store.fixtureParent = parent.path
        let target = container.appendingPathComponent(FacebookGlassStore.overridePath)
        func raw() throws -> Data? { fm.fileExists(atPath: target.path) ? try Data(contentsOf: target) : nil }
        try expect(store.discover() == container.path, "真实发现循环")
        try expect(!store.inspect(container: container.path).enabled, "无覆盖时不伪报已开启")
        try expect(!fm.fileExists(atPath: backup.path), "检测零写入")
        _ = try store.change(container: container.path, operation: .setEnabled(true))
        try expect(store.inspect(container: container.path).enabled, "开启与回读")
        let count = try fm.contentsOfDirectory(atPath: backup.appendingPathComponent("History").path).count
        _ = try store.change(container: container.path, operation: .setEnabled(true))
        try expect(fm.contentsOfDirectory(atPath: backup.appendingPathComponent("History").path).count == count, "重复操作零写入")
        _ = try store.change(container: container.path, operation: .setEnabled(false))
        try expect(FacebookOverrides(data: raw()).values == [0: false, 139: false], "关闭两项")
        _ = try store.change(container: container.path, operation: .restore)
        try expect(raw() == nil, "恢复并删除新建文件")
        try expect(Data(contentsOf: main) == mainBytes, "主表不变")
        try expect(Data(contentsOf: mapURL) == map, "映射不变")

        // 新容器的首次状态含自有覆盖，验证恢复合并和权限保留。
        try fm.removeItem(at: backup)
        try original.write(to: target)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
        _ = try store.change(container: container.path, operation: .setEnabled(true))
        try expect(fm.attributesOfItem(atPath: target.path)[.posixPermissions] as? Int == 0o600, "权限保留")
        try json(refreshed).write(to: target)
        _ = try store.change(container: container.path, operation: .restore)
        try expect(object(raw()!) == object(restored), "文件恢复保留并发灰度新值")
        let before = try raw()
        store.failAfterWrite = true
        try rejects("写后失败") { _ = try store.change(container: container.path, operation: .setEnabled(true)) }
        try expect(raw() == before, "写后失败回滚")
        store.failAfterWrite = false
        store.beforeWrite = { try Data("changed".utf8).write(to: mapURL) }
        try rejects("映射并发变化") { _ = try store.change(container: container.path, operation: .setEnabled(true)) }
        try expect(raw() == before, "并发变化零覆盖写入")
        store.beforeWrite = nil
        try map.write(to: mapURL)
        store.metadataReadFailure = EACCES
        try expect(store.discover() == container.path, "元数据不可读时校验映射")
        store.metadataReadFailure = nil
        try identity("group.other.app")
        try rejects("其他应用标识") { _ = try store.discover() }
        try identity(FacebookGlassStore.group)
        let second = parent.appendingPathComponent(UUID().uuidString)
        try fm.copyItem(at: container, to: second)
        try rejects("多匹配") { _ = try store.discover() }
        try fm.removeItem(at: second)
        try fm.removeItem(at: target)
        let outside = temp.appendingPathComponent("outside.json")
        try original.write(to: outside)
        try fm.createSymbolicLink(atPath: target.path, withDestinationPath: outside.path)
        try rejects("符号链接") { _ = try store.change(container: container.path, operation: .setEnabled(true)) }
        try expect(Data(contentsOf: outside) == original, "链接外内容不变")
        print("Facebook 覆盖、发现、备份恢复、并发和回滚测试通过")
    }
}
