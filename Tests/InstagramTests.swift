import Foundation
import Darwin

private func expect(_ value: @autoclosure () throws -> Bool, _ message: String) throws {
    if try !value() { throw instagramIssue("测试失败，" + message) }
}
private func rejects(_ message: String, _ operation: () throws -> Void) throws {
    do { try operation() } catch { return }
    throw instagramIssue("预期拒绝，" + message)
}
private func put(_ data: inout Data, _ offset: Int, _ value: UInt64, _ width: Int) {
    for i in 0..<width { data[offset + i] = UInt8(truncatingIfNeeded: value >> (8 * i)) }
}
private func sample() -> (Data, Data) {
    var map = "v2,\(InstagramConfiguration.schema),5708\n"
    for group in 0..<5708 {
        map += group == 0xb30 ? "*,,1805e\n,,8,1394\n" : "*,-1,\(String(group, radix: 16))\n"
    }
    let count = 7567, integers = 104, metadata = integers + 4 + count * 8
    var data = Data(repeating: 0, count: metadata + 4 + count * 4)
    data.replaceSubrange(0..<4, with: [0x3c, 0xf1, 0x01, 0x08])
    put(&data, 4, UInt64(data.count), 4)
    put(&data, 8, 32, 4)
    put(&data, 16, 14, 2)
    put(&data, 18, 16, 2)
    put(&data, 20, 4, 2)
    put(&data, 26, 8, 2)
    put(&data, 28, 12, 2)
    put(&data, 40, 24, 4)
    put(&data, 44, 20, 4)
    put(&data, 48, UInt64(integers - 48), 4)
    put(&data, 52, UInt64(metadata - 52), 4)
    put(&data, 64, 32, 4)
    data.replaceSubrange(68..<100, with: InstagramConfiguration.schema.utf8)
    put(&data, integers, UInt64(count), 4)
    put(&data, metadata, UInt64(count), 4)
    return (data, Data(map.utf8))
}

@main
struct InstagramTests {
    static func main() throws {
        let arguments = CommandLine.arguments
        let pair: (Data, Data)
        if arguments.count > 1 {
            let root = URL(fileURLWithPath: arguments[1])
            let revision = try String(contentsOf: root.appendingPathComponent("latest.idx"), encoding: .utf8)
            pair = (try Data(contentsOf: root.appendingPathComponent(revision + ".mctable")),
                    try Data(contentsOf: root.appendingPathComponent("params_map.txt")))
        } else { pair = sample() }
        let original = try InstagramConfiguration(table: pair.0, map: pair.1)
        let disabled = try original.setting(0)
        let enabled = try original.setting(1)
        try expect(InstagramConfiguration(table: enabled, map: pair.1).value == 1, "编码回读")
        let differences = zip(disabled, enabled).filter { $0 != $1 }.count
        try expect(differences == 1 && disabled.count == enabled.count, "只修改目标整数")
        for size in [0, 4, 8, 16, 40, pair.0.count - 1] {
            try rejects("截断表 \(size)") { _ = try InstagramConfiguration(table: Data(pair.0.prefix(size)), map: pair.1) }
        }
        var broken = pair.0
        put(&broken, 8, 0xffffffff, 4)
        try rejects("根偏移越界") { _ = try InstagramConfiguration(table: broken, map: pair.1) }
        broken = pair.0
        put(&broken, original.valueOffset, 9, 8)
        try rejects("未知样式") { _ = try InstagramConfiguration(table: broken, map: pair.1) }
        let wrongMap = Data(String(decoding: pair.1, as: UTF8.self).replacingOccurrences(of: "8767973142b5707a0c31028cde25d1dc", with: String(repeating: "0", count: 32)).utf8)
        try rejects("未知映射") { _ = try InstagramConfiguration(table: pair.0, map: wrongMap) }
        let duplicate = Data(String(decoding: pair.1, as: UTF8.self).replacingOccurrences(of: ",,8,1394\n", with: ",,8,1394\n,,8,1394\n").utf8)
        try rejects("重复参数") { _ = try InstagramConfiguration(table: pair.0, map: duplicate) }

        let fm = FileManager.default
        let temporary = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("instagram-tests-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: temporary) }
        let container = temporary.appendingPathComponent(UUID().uuidString)
        let configs = container.appendingPathComponent(InstagramGlassStore.relative)
        let backup = temporary.appendingPathComponent("backups")
        try fm.createDirectory(at: configs, withIntermediateDirectories: true)
        let identity = try PropertyListSerialization.data(fromPropertyList: ["MCMMetadataIdentifier": InstagramGlassStore.group], format: .binary, options: 0)
        try identity.write(to: container.appendingPathComponent(".com.apple.mobile_container_manager.metadata.plist"))
        func file(_ account: String, _ name: String) -> URL { configs.appendingPathComponent(account + ".data/" + name) }
        func writeAccount(_ account: String, _ value: Int64) throws {
            try fm.createDirectory(at: file(account, ""), withIntermediateDirectories: true)
            try original.setting(value).write(to: file(account, "25.mctable"))
            try pair.1.write(to: file(account, "params_map.txt"))
            try Data("25".utf8).write(to: file(account, "latest.idx"))
        }
        try writeAccount("123456789", 2)
        try writeAccount("987654321", 0)
        try writeAccount("111111111", 0)
        try wrongMap.write(to: file("111111111", "params_map.txt"))
        var store = InstagramGlassStore(backupRoot: backup)
        store.fixtureRoot = container.path
        let state = try store.inspect(container: container.path)
        try expect(state.accounts.count == 3 && state.accounts.filter(\.readable).count == 2, "账号识别与错误隔离")
        try expect(!fm.fileExists(atPath: backup.path), "检测无写入")
        let account = "123456789", second = "987654321"
        let target = file(account, "mc_overrides.json")
        func raw() throws -> Data? { fm.fileExists(atPath: target.path) ? try Data(contentsOf: target) : nil }
        func stateValue() throws -> Int64? { try InstagramOverrides(data: raw()).value }
        func object(_ url: URL) throws -> [String: Any] { try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any] }
        let originalMain = try Data(contentsOf: file(account, "25.mctable"))
        let otherMain = try Data(contentsOf: file(second, "25.mctable"))
        _ = try store.change(container: container.path, account: account, operation: .setEnabled(true))
        try expect(stateValue() == 2, "默认开启系统样式 2")
        try expect(Data(contentsOf: file(account, "25.mctable")) == originalMain, "主表不变")
        try expect(Data(contentsOf: file(second, "25.mctable")) == otherMain, "账号隔离")
        let history = backup.appendingPathComponent("History")
        let count = try fm.contentsOfDirectory(atPath: history.path).count
        _ = try store.change(container: container.path, account: account, operation: .setEnabled(true))
        try expect(fm.contentsOfDirectory(atPath: history.path).count == count, "重复操作零写入")
        _ = try store.change(container: container.path, account: account, operation: .setEnabled(true, style: .instagram))
        try expect(stateValue() == 1, "样式 1")
        _ = try store.change(container: container.path, account: account, operation: .setEnabled(false))
        try expect(stateValue() == 0, "关闭覆盖")
        _ = try store.change(container: container.path, account: account, operation: .restore)
        try expect(!fm.fileExists(atPath: target.path), "恢复原本不存在的覆盖文件")
        _ = try store.change(container: container.path, account: account, operation: .setEnabled(true))
        var newer = disabled
        newer[original.valueOffset - 8] ^= 0x55
        try newer.write(to: file(account, "31.mctable"))
        try Data("31".utf8).write(to: file(account, "latest.idx"))
        try expect(store.inspect(container: container.path).accounts.first { $0.id == account }?.value == 2, "换表后覆盖优先")
        var dictionary = try object(target)
        dictionary[InstagramOverrides.key] = ["1: tab_bar_style: 2", "7: keep: true"]
        dictionary["other"] = ["nested": [1, 2], "flag": true]
        try JSONSerialization.data(withJSONObject: dictionary).write(to: target)
        _ = try store.change(container: container.path, account: account, operation: .restore)
        let restored = try object(target)
        try expect(restored[InstagramOverrides.key] as? [String] == ["7: keep: true"], "恢复保留同组其他参数")
        try expect(NSDictionary(dictionary: restored["other"] as! [String: Any]).isEqual(to: dictionary["other"] as! [String: Any]), "其他组原样保留")
        let before = try Data(contentsOf: target)
        var failing = store
        failing.failAfterWrite = true
        try rejects("回读失败回滚") { _ = try failing.change(container: container.path, account: account, operation: .setEnabled(false)) }
        try expect(Data(contentsOf: target) == before, "回滚恢复原始字节")
        var concurrent = store
        concurrent.beforeWrite = { try Data("{}".utf8).write(to: target) }
        try rejects("并发变化") { _ = try concurrent.change(container: container.path, account: account, operation: .setEnabled(false)) }
        try expect(Data(contentsOf: target) == Data("{}".utf8), "并发新值未覆盖")
        try fm.removeItem(at: target)
        try rejects("新建失败回滚") { _ = try failing.change(container: container.path, account: account, operation: .setEnabled(false)) }
        try expect(!fm.fileExists(atPath: target.path), "回滚删除新建文件")
        try fm.createSymbolicLink(at: target, withDestinationURL: file(second, "25.mctable"))
        try rejects("符号链接") { _ = try store.change(container: container.path, account: account, operation: .setEnabled(true)) }
        try fm.removeItem(at: target)
        let target2 = file(second, "mc_overrides.json")
        let initial = Data("{ \"98398:ig_ios_igds_lucent_m1\": [\"7: keep: false\",\"1: previous_name: 1\"], \"other\": {\"v\":4} }".utf8)
        try initial.write(to: target2)
        _ = try store.change(container: container.path, account: second, operation: .setEnabled(true))
        _ = try store.change(container: container.path, account: second, operation: .restore)
        try expect(Data(contentsOf: target2) == initial, "已有覆盖精确恢复原始字节")
        _ = try store.change(container: container.path, account: second, operation: .setEnabled(true))
        var changed = try object(target2)
        changed["other"] = ["v": 99]
        changed[InstagramOverrides.key] = ["7: keep: true", "1: tab_bar_style: 2", "8: added: abc"]
        try JSONSerialization.data(withJSONObject: changed).write(to: target2)
        _ = try store.change(container: container.path, account: second, operation: .restore)
        let after = try object(target2)
        try expect((after["other"] as? [String: Int])?["v"] == 99, "恢复保留其他组新值")
        try expect(after[InstagramOverrides.key] as? [String] == ["7: keep: true", "1: previous_name: 1", "8: added: abc"], "仅恢复目标参数")
        for text in ["{", "[]", "{\"98398:x\":false}", "{\"98398:x\":[\"1: style: 1\",\"1: style: 2\"]}", "{\"98398:x\":[],\"98398:y\":[]}"] {
            try rejects("异常覆盖文件") { _ = try InstagramOverrides(data: Data(text.utf8)) }
        }
        try expect(Data(contentsOf: file(account, "31.mctable")) == newer, "服务端主表保持原字节")
        try expect(Data(contentsOf: file(second, "25.mctable")) == otherMain, "其他账号主表保持原字节")
        try rejects("账号路径穿越") { _ = try store.change(container: container.path, account: "../123456789", operation: .setEnabled(true)) }
        try rejects("容器子目录") { _ = try store.inspect(container: configs.path) }
        // 覆盖 18PM 目录存在、root-only 元数据不可读的场景，实际执行同一发现流程。
        var discovery = store
        discovery.fixtureParent = temporary.path
        discovery.metadataReadFailure = EACCES
        try expect(discovery.discover() == container.path, "元数据权限拒绝时自动确认 IG 配置")
        let noMetadata = container.appendingPathComponent(".com.apple.mobile_container_manager.metadata.plist")
        try fm.removeItem(at: noMetadata)
        discovery.metadataReadFailure = nil
        try expect(discovery.discover() == container.path, "元数据缺失时自动确认")
        try expect(discovery.inspect(container: container.path).accounts.filter(\.readable).count == 2, "元数据缺失时仍可读取账号")
        let wrongIdentity = try PropertyListSerialization.data(fromPropertyList: ["MCMMetadataIdentifier": "group.other.app"], format: .binary, options: 0)
        try wrongIdentity.write(to: noMetadata)
        try rejects("明确属于其他应用时不得用配置绕过") { _ = try discovery.discover() }
        try identity.write(to: noMetadata)
        let another = temporary.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: another.appendingPathComponent("Documents"), withIntermediateDirectories: true)
        try fm.copyItem(at: configs, to: another.appendingPathComponent(InstagramGlassStore.relative))
        try rejects("多个有效候选不得猜选") { _ = try discovery.discover() }
        try wrongIdentity.write(to: another.appendingPathComponent(".com.apple.mobile_container_manager.metadata.plist"))
        try expect(discovery.discover() == container.path, "排除其他应用容器")
        discovery.metadataReadFailure = EPERM
        try Data("bad-map".utf8).write(to: another.appendingPathComponent(InstagramGlassStore.relative + "/123456789.data/params_map.txt"))
        try Data("bad-map".utf8).write(to: another.appendingPathComponent(InstagramGlassStore.relative + "/987654321.data/params_map.txt"))
        try expect(discovery.discover() == container.path, "配置兜底拒绝未知映射")
        print(arguments.count > 1 ? "Instagram 真实样本及覆盖事务通过" : "Instagram 两种样式、单项覆盖、关闭恢复、其他灰度保留、账号隔离、换表、并发拒绝和回滚通过")
    }
}
