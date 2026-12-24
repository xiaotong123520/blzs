import Foundation
import Darwin

@main
struct BiliFileTests {
    static func main() throws {
        let fs = FileManager.default
        let workspace = fs.temporaryDirectory.appendingPathComponent("BiliTests-" + UUID().uuidString)
        try fs.createDirectory(at: workspace, withIntermediateDirectories: true)
        defer { try? fs.removeItem(at: workspace) }
        let bundle = "tv.danmaku.bilianime", international = "com.bilibili.inter", model = "iPhone19,7"
        var count = 0
        func check(_ condition: Bool, _ message: String) {
            precondition(condition, message)
            count += 1
        }
        func expectFailure(_ text: String? = nil, _ operation: () throws -> Void) {
            do { try operation(); preconditionFailure("应拒绝此次操作") }
            catch { if let text { check(error.localizedDescription.contains(text), error.localizedDescription) } else { count += 1 } }
        }
        func sample(marker: String = "original", version: Int = 42, list: [[String: Any]] = []) throws -> Data {
            let json: [String: Any] = ["p": "ios", "v": version, "list": list, "props": ["keep": marker]]
            let data = try JSONSerialization.data(withJSONObject: json)
            return try PropertyListSerialization.data(fromPropertyList: ["prod_data": String(decoding: data, as: UTF8.self), "prod_version": String(version), "other": marker], format: .binary, options: 0)
        }
        func contents(_ data: Data) throws -> ([String: Any], [String: Any], [[String: Any]]) {
            let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as! [String: Any]
            let json = try JSONSerialization.jsonObject(with: Data((plist["prod_data"] as! String).utf8)) as! [String: Any]
            return (plist, json, json["list"] as! [[String: Any]])
        }
        func fixture(_ id: String = UUID().uuidString, targetBundle: String = "tv.danmaku.bilianime", source: Data? = nil) throws -> (BiliGlassStore, URL, URL) {
            let root = workspace.appendingPathComponent(id)
            let target = root.appendingPathComponent(BiliGlassStore.relativePath)
            try fs.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try (source ?? sample()).write(to: target)
            let metadata = try PropertyListSerialization.data(fromPropertyList: ["MCMMetadataIdentifier": targetBundle], format: .binary, options: 0)
            try metadata.write(to: root.appendingPathComponent(".com.apple.mobile_container_manager.metadata.plist"))
            var store = BiliGlassStore(backupRoot: workspace.appendingPathComponent("Backups"))
            store.fixtureRoot = root.path
            return (store, root, target)
        }
        let (store, root, target) = try fixture()
        let original = try Data(contentsOf: target)
        let originalAttributes = try fs.attributesOfItem(atPath: target.path)
        let discovery = try store.discover(bundle: bundle)
        check(discovery.0 == root.path, "发现目录")
        let initial = try store.inspect(container: root.path, bundle: bundle, model: model)
        check(!initial.enabled && !initial.canRestore, "原始状态")
        check(try Data(contentsOf: target) == original, "自动检测不改写配置")
        check(!fs.fileExists(atPath: store.backupRoot.path), "自动检测不创建备份或事务")
        let detectedAttributes = try fs.attributesOfItem(atPath: target.path)
        check(detectedAttributes[.modificationDate] as? Date == originalAttributes[.modificationDate] as? Date, "自动检测不修改文件时间")
        try fs.setAttributes([.posixPermissions: 0o640], ofItemAtPath: target.path)
        _ = try store.change(container: root.path, bundle: bundle, model: model, operation: .setEnabled(true))
        let enabled = try BiliConfiguration(Data(contentsOf: target))
        check(enabled.enabled && enabled.devices == [model] && enabled.pinned, "仅加入运行设备")
        check((try fs.attributesOfItem(atPath: target.path)[.posixPermissions] as? NSNumber)?.intValue == 0o640, "保留文件权限")
        let state = try store.inspect(container: root.path, bundle: bundle, model: model)
        check(state.enabled && state.canRestore, "开启后检查")
        var driftedDiscovery = store
        driftedDiscovery.discoveryPath = workspace.appendingPathComponent("helper-container").path
        for _ in 0..<3 {
            let refreshed = try driftedDiscovery.resolve(bundle: bundle, model: model, preferredContainer: root.path)
            check(refreshed.0.enabled && refreshed.0.container == root.path, "写入后重复刷新复查已验证目录")
        }
        expectFailure { _ = try driftedDiscovery.resolve(bundle: bundle, model: model) }
        let fallback = try store.resolve(bundle: bundle, model: model, preferredContainer: workspace.appendingPathComponent("removed-install").path)
        check(fallback.0.container == root.path, "旧目录失效时重新发现并验证目标")
        var ownStore = BiliGlassStore(backupRoot: workspace.appendingPathComponent("own-backups"))
        ownStore.fixtureRoot = NSHomeDirectory()
        expectFailure("自身目录") { _ = try ownStore.inspect(container: NSHomeDirectory(), bundle: bundle, model: model) }
        check(!(try store.inspect(container: root.path, bundle: bundle, model: "iPhone12,8")).enabled, "其他机型不能误判开启")
        let first = try Data(contentsOf: target)
        _ = try store.change(container: root.path, bundle: bundle, model: model, operation: .setEnabled(true))
        check(try Data(contentsOf: target) == first, "重复开启不重复加入机型")
        let baseline = workspace.appendingPathComponent("Backups/\(bundle)/\(root.lastPathComponent)/OriginalSettings.plist")
        let saved = try Data(contentsOf: baseline)
        let record = try PropertyListSerialization.propertyList(from: saved, format: nil) as! [String: Any]
        check(record["data"] as? Data == original, "首次完整备份")
        _ = try store.change(container: root.path, bundle: bundle, model: model, operation: .setEnabled(false))
        let disabled = try BiliConfiguration(Data(contentsOf: target))
        check(!disabled.enabled && disabled.devices == [model] && disabled.version == "42", "关闭与版本解锁")
        check(try Data(contentsOf: baseline) == saved, "重复操作不覆盖首次基线")
        // 模拟其他实验更新；恢复不得覆盖新字段或把服务端版本倒退。
        let updated = try sample(marker: "new", version: 1000000, list: [
            ["n": BiliConfiguration.flag, "v": "true", "pv": 99],
            ["n": BiliConfiguration.models, "v": "[\"\(model)\"]"], ["n": "other", "v": "new"]])
        try updated.write(to: target)
        _ = try store.change(container: root.path, bundle: bundle, model: model, operation: .restore)
        let restored = try contents(Data(contentsOf: target))
        check(restored.0["other"] as? String == "new" && (restored.1["props"] as? [String: String])?["keep"] == "new", "保留外部新字段")
        check(restored.2.count == 1 && restored.2[0]["n"] as? String == "other", "恢复删除本工具新增灰度")
        check(try BiliConfiguration(Data(contentsOf: target)).revision == 1000000, "保留服务端新版号")
        let existing = try sample(list: [["n": BiliConfiguration.flag, "v": "false", "pv": 77], ["n": BiliConfiguration.models, "v": "[\"iPhone12,8\"]", "pv": 78]])
        let (oldStore, oldRoot, oldTarget) = try fixture(source: existing)
        _ = try oldStore.change(container: oldRoot.path, bundle: bundle, model: model, operation: .setEnabled(true))
        check(try BiliConfiguration(Data(contentsOf: oldTarget)).devices == ["iPhone12,8", model], "保留原有机型")
        _ = try oldStore.change(container: oldRoot.path, bundle: bundle, model: model, operation: .restore)
        check(try contents(Data(contentsOf: oldTarget)).2[0]["pv"] as? Int == 77, "保留条目元数据")
        check(try BiliConfiguration(Data(contentsOf: oldTarget)).devices == ["iPhone12,8"], "恢复原白名单")
        let (intlStore, intlRoot, intlTarget) = try fixture(targetBundle: international)
        _ = try intlStore.change(container: intlRoot.path, bundle: international, model: "iPhone99,1", operation: .setEnabled(true))
        check(try BiliConfiguration(Data(contentsOf: intlTarget)).devices == ["iPhone99,1"], "国际版独立写入未来机型")
        check(try Data(contentsOf: baseline) == saved, "国内国际备份隔离")
        expectFailure("其他应用") { _ = try store.inspect(container: root.path, bundle: international, model: model) }
        expectFailure { _ = try store.inspect(container: root.path, bundle: "com.tencent.mqq", model: model) }
        expectFailure { _ = try store.inspect(container: root.path + "/../" + root.lastPathComponent, bundle: bundle, model: model) }
        expectFailure { _ = try store.inspect(container: workspace.path, bundle: bundle, model: model) }
        let (emptyStore, emptyRoot, emptyTarget) = try fixture()
        expectFailure("没有可恢复") { _ = try emptyStore.change(container: emptyRoot.path, bundle: bundle, model: model, operation: .restore) }
        try fs.removeItem(at: emptyTarget)
        try fs.createSymbolicLink(at: emptyTarget, withDestinationURL: target)
        expectFailure("符号链接") { _ = try emptyStore.change(container: emptyRoot.path, bundle: bundle, model: model, operation: .setEnabled(true)) }
        let (raceStore, raceRoot, raceTarget) = try fixture()
        var concurrent = raceStore
        let changed = try sample(marker: "concurrent")
        concurrent.beforeWrite = { try changed.write(to: raceTarget) }
        expectFailure("发生变化") { _ = try concurrent.change(container: raceRoot.path, bundle: bundle, model: model, operation: .setEnabled(true)) }
        check(try Data(contentsOf: raceTarget) == changed, "不覆盖并发修改")
        let (failureStore, failureRoot, failureTarget) = try fixture()
        var failing = failureStore
        let before = try Data(contentsOf: failureTarget)
        var writes = 0
        failing.testWriter = { data, url in
            writes += 1
            try (writes == 1 ? Data("partial".utf8) : data).write(to: url)
            if writes == 1 { throw NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "模拟写入失败"]) }
        }
        expectFailure("已恢复") { _ = try failing.change(container: failureRoot.path, bundle: bundle, model: model, operation: .setEnabled(true)) }
        let rolledBack = try Data(contentsOf: failureTarget)
        check(writes == 2 && rolledBack == before, "部分写入失败回滚")
        let (readStore, readRoot, readTarget) = try fixture()
        var mismatch = readStore
        var attempts = 0
        let readOriginal = try Data(contentsOf: readTarget)
        mismatch.testWriter = { data, url in
            attempts += 1
            try (attempts == 1 ? Data("corrupt".utf8) : data).write(to: url)
        }
        expectFailure("回读不一致") { _ = try mismatch.change(container: readRoot.path, bundle: bundle, model: model, operation: .setEnabled(true)) }
        check(try Data(contentsOf: readTarget) == readOriginal, "回读失败回滚")
        var denied = readStore
        let blocked = workspace.appendingPathComponent("not-a-directory")
        try Data([0]).write(to: blocked)
        denied = BiliGlassStore(backupRoot: blocked)
        denied.fixtureRoot = readRoot.path
        expectFailure { _ = try denied.change(container: readRoot.path, bundle: bundle, model: model, operation: .setEnabled(true)) }
        check(try Data(contentsOf: readTarget) == readOriginal, "备份失败禁止写入")
        // 重现真机：业务文件可读写，系统容器元数据不可读。
        let (protectedStore, protectedRoot, protectedTarget) = try fixture()
        let protectedMetadata = protectedRoot.appendingPathComponent(".com.apple.mobile_container_manager.metadata.plist")
        let metadataOriginal = try Data(contentsOf: protectedMetadata)
        let protectedOriginal = try Data(contentsOf: protectedTarget)
        try fs.setAttributes([.posixPermissions: 0o000], ofItemAtPath: protectedMetadata.path)
        defer { try? fs.setAttributes([.posixPermissions: 0o600], ofItemAtPath: protectedMetadata.path) }
        let deniedDescriptor = open(protectedMetadata.path, O_RDONLY)
        if deniedDescriptor >= 0 { close(deniedDescriptor) }
        check(deniedDescriptor < 0, "已重现系统元数据拒绝读取")
        let protectedInitial = try protectedStore.inspect(container: protectedRoot.path, bundle: bundle, model: model)
        check(!protectedInitial.enabled, "系统元数据不可读仍可检测业务配置")
        check(try Data(contentsOf: protectedTarget) == protectedOriginal, "权限拒绝场景检测不写配置")
        check(!fs.fileExists(atPath: protectedStore.backupRoot.appendingPathComponent(bundle).appendingPathComponent(protectedRoot.lastPathComponent).path), "权限拒绝场景检测不创建备份")
        _ = try protectedStore.change(container: protectedRoot.path, bundle: bundle, model: model, operation: .setEnabled(true))
        check(try BiliConfiguration(Data(contentsOf: protectedTarget)).devices == [model], "用户开启后仍可写业务配置")
        _ = try protectedStore.change(container: protectedRoot.path, bundle: bundle, model: model, operation: .restore)
        check(!(try BiliConfiguration(Data(contentsOf: protectedTarget))).enabled, "系统元数据不可读仍可恢复业务配置")
        check((try fs.attributesOfItem(atPath: protectedMetadata.path)[.posixPermissions] as? NSNumber)?.intValue == 0, "系统元数据权限保持原样")
        try fs.setAttributes([.posixPermissions: 0o600], ofItemAtPath: protectedMetadata.path)
        check(try Data(contentsOf: protectedMetadata) == metadataOriginal, "系统元数据内容保持原样")
        check(BiliDevice.isValid("iPhone99,1") && !BiliDevice.isValid("arm64") && !BiliDevice.isValid("iPhone"), "设备标识校验")
        print("BiliFileTests: \(count) checks passed")
    }
}
