import Foundation

struct BiliConfiguration {
    typealias Object = [String: Any]
    static let flag = "dd.adaptive_layout.enabled"
    static let models = "adaptive_layout.ios_models"
    private var root: Object
    private var payload: Object
    private var entries: [Object]
    let original: Data
    let enabled: Bool
    let devices: [String]
    let version: String
    let revision: Int
    let pinned: Bool

    enum Issue: LocalizedError {
        case invalid, duplicate, verification, device
        var errorDescription: String? {
            switch self {
            case .invalid: GL("当前 B 站的 dd_core_data.plist 配置结构不受支持，未修改文件。")
            case .duplicate: GL("配置中存在重复的自适应布局条目，无法安全修改。")
            case .verification: GL("生成的配置未通过回读验证。")
            case .device: GL("无法获取当前 iPhone 的有效硬件标识，已停止写入。")
            }
        }
    }

    init(_ data: Data) throws {
        guard let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? Object,
              let value = plist["prod_data"] as? String,
              let json = try JSONSerialization.jsonObject(with: Data(value.utf8)) as? Object,
              json["p"] as? String == "ios", let revision = json["v"] as? Int,
              let version = plist["prod_version"] as? String,
              let list = json["list"] as? [Object] else { throw Issue.invalid }
        func entry(_ name: String) throws -> String? {
            let matches = list.filter { $0["n"] as? String == name }
            guard matches.count < 2 else { throw Issue.duplicate }
            guard let first = matches.first else { return nil }
            guard let text = first["v"] as? String else { throw Issue.invalid }
            return text
        }
        let flag = try entry(Self.flag) ?? "false"
        guard ["true","false"].contains(flag) else { throw Issue.invalid }
        let raw = try entry(Self.models) ?? "[]"
        devices = try JSONDecoder().decode([String].self, from: Data(raw.utf8))
        enabled = flag == "true"
        self.version = version
        self.revision = revision
        pinned = version == "999999" && revision == 999999
        original = data
        root = plist
        payload = json
        entries = list
    }

    func export(for model: String) throws -> Data {
        try settingEnabled(true, for: model)
    }

    func settingEnabled(_ enabled: Bool, for model: String, baseline: Self? = nil) throws -> Data {
        guard model.range(of: "^iPhone[0-9]+,[0-9]+\\z", options: .regularExpression) != nil else { throw Issue.device }
        if enabled && self.enabled && devices.contains(model) && pinned { return original }
        var list = entries
        func update(_ name: String, _ value: String) {
            if let index = list.firstIndex(where: { $0["n"] as? String == name }) {
                list[index]["v"] = value
            } else {
                list.append(["n": name, "v": value, "pv": 42469])
            }
        }
        var models = devices
        if enabled && !models.contains(model) { models.append(model) }
        update(Self.flag, enabled ? "true" : "false")
        if enabled { update(Self.models, String(decoding: try JSONEncoder().encode(models), as: UTF8.self)) }
        // 仅调整副本中的两层版本号，保留其他实验和未知字段。
        var json = payload
        json["list"] = list
        var plist = root
        if enabled {
            json["v"] = 999999
            plist["prod_version"] = "999999"
        } else if let baseline {
            restoreVersions(from: baseline, json: &json, plist: &plist)
        }
        let result = try encode(json: json, plist: plist)
        let check = try Self(result)
        guard check.enabled == enabled, check.devices == models, !enabled || check.pinned else { throw Issue.verification }
        return result
    }

    func restoring(_ baseline: Self) throws -> Data {
        var list = entries
        // 只还原两项实验的值，保留其他实验及已有条目的新元数据。
        for name in [Self.flag, Self.models] {
            let saved = baseline.entries.first { $0["n"] as? String == name }
            if let index = list.firstIndex(where: { $0["n"] as? String == name }) {
                if let saved { list[index]["v"] = saved["v"] }
                else { list.remove(at: index) }
            } else if let saved { list.append(saved) }
        }
        var json = payload
        var plist = root
        json["list"] = list
        restoreVersions(from: baseline, json: &json, plist: &plist)
        let result = try encode(json: json, plist: plist)
        let check = try Self(result)
        guard check.enabled == baseline.enabled, check.devices == baseline.devices else { throw Issue.verification }
        return result
    }

    private func restoreVersions(from baseline: Self, json: inout Object, plist: inout Object) {
        // 服务端若已更新版本，不把它倒退成首次备份的版本。
        if revision == 999999 { json["v"] = baseline.revision }
        if version == "999999" { plist["prod_version"] = baseline.version }
    }

    private func encode(json: Object, plist: Object) throws -> Data {
        var plist = plist
        plist["prod_data"] = String(decoding: try JSONSerialization.data(withJSONObject: json, options: [.withoutEscapingSlashes, .sortedKeys]), as: UTF8.self)
        // 二进制 plist 的键顺序不固定，内容未变时直接保留源文件。
        if NSDictionary(dictionary: plist).isEqual(to: root) { return original }
        return try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
    }
}
