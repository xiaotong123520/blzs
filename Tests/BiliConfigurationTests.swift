import Foundation

@main
struct BiliConfigurationTests {
    static func main() throws {
        typealias Object = BiliConfiguration.Object
        func sample(_ list: [Object]) throws -> Data {
            let json: Object = ["p":"ios","v":42,"list":list,"props":["keep":true]]
            let raw = try JSONSerialization.data(withJSONObject: json)
            return try PropertyListSerialization.data(fromPropertyList: ["prod_data":String(decoding: raw, as: UTF8.self),"prod_version":"42","other":"keep"], format:.binary, options:0)
        }
        let old: Object = ["n":BiliConfiguration.models,"v":"[\"iPhone12,8\"]","pv":77]
        let source = try sample([old,["n":"other","v":"keep"]])
        let config = try BiliConfiguration(source)
        let model = "iPhone19,7"
        let data = try config.export(for:model)
        let result = try BiliConfiguration(data)
        precondition(result.enabled && result.pinned && config.original == source && !config.enabled)
        let again = try BiliConfiguration(result.export(for:model))
        precondition(again.devices == ["iPhone12,8",model])
        let plist = try PropertyListSerialization.propertyList(from:data, format:nil) as! Object
        let json = try JSONSerialization.jsonObject(with:Data((plist["prod_data"] as! String).utf8)) as! Object
        let list = json["list"] as! [Object]
        precondition(plist["other"] as? String == "keep" && list[0]["pv"] as? Int == 77 && list[1]["v"] as? String == "keep")
        let fresh = try BiliConfiguration(BiliConfiguration(sample([])).export(for:model))
        precondition(fresh.devices == [model])
        let disabled = try BiliConfiguration(result.settingEnabled(false, for: model, baseline: config))
        precondition(!disabled.enabled && disabled.devices == result.devices && disabled.version == "42" && disabled.revision == 42)
        let restored = try BiliConfiguration(result.restoring(config))
        precondition(!restored.enabled && restored.devices == config.devices && restored.version == config.version)
        let empty = try BiliConfiguration(sample([]))
        let removed = try BiliConfiguration(BiliConfiguration(empty.export(for: model)).restoring(empty))
        precondition(!removed.enabled && removed.devices.isEmpty)
        for hardware in ["iPhone12,8", "iPhone19,3", "iPhone19,7", "iPhone99,42"] {
            let patched = try BiliConfiguration(empty.export(for: hardware))
            precondition(patched.devices == [hardware])
            let repeated = try BiliConfiguration(patched.export(for: hardware))
            precondition(repeated.devices == [hardware])
        }
        for badModel in ["iPhone", "iPhone Pro", "arm64", "iPad16,1", "iPhone19,7/..", "iPhone19,7\n"] {
            precondition((try? empty.export(for: badModel)) == nil)
        }
        for bad in [Data(), try sample([old,old]),try sample([["n":BiliConfiguration.models,"v":"{}"]])] {
            precondition((try? BiliConfiguration(bad)) == nil)
        }
        print("BiliConfiguration tests passed")
    }
}
