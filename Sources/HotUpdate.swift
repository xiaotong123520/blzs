import Foundation
import SwiftUI

// 热更新：全部配置化。分组/抽屉/文案/顺序/显隐/App 列表/实验键/方案/公告
// 都从 GitHub 远程 config.json 拉取，改仓库文件即可生效，不用重装。
// 只有全新原生机制（新模块代码）才需新包，界面已说明。
struct RemoteConfig: Codable {
    var version: Int
    var announcement: String?
    var experimentKeys: [String]?
    var extraApps: [RemoteApp]?
    /// 按 Bundle ID 的远程方案：未实现液态的 App（如网易云）靠改 config 热更新，
    /// 不用发新包。status: experimental=实验未保证 / verified=已验证；group: verified/experiment
    var appSchemes: [String: AppScheme]?
    var ui: UIConfig?
    var author: AuthorConfig?
    var features: FeaturesConfig?
    var experiment: ExperimentConfig?
    /// 图标热更新：Bundle ID -> 图标 URL，改 config 即可换详情页/首页图标，不用新包
    var iconURLs: [String: String]?
    /// 本次解码中有效（含显式 null）的字段名，不参与编码；
    /// 缺失/类型错的字段不在其中，合并时回退旧配置值。见下方容错解码。
    var decodedKeys: Set<String> = []
    enum CodingKeys: String, CodingKey {
        case version, announcement, experimentKeys, extraApps, appSchemes
        case ui, author, features, experiment, iconURLs
    }
    struct RemoteApp: Codable {
        var name: String; var bundleID: String
        enum CodingKeys: String, CodingKey { case name, bundleID }
    }
    struct AppScheme: Codable {
        var name: String?
        var status: String?
        var group: String?
        var category: String?
        var note: String?
        var keys: [String]?
        enum CodingKeys: String, CodingKey { case name, status, group, category, note, keys }
    }
    struct UIConfig: Codable {
        var appTitle: String?
        var heroTitle: String?
        var heroSubtitle: String?
        var heroBadges: [String]?
        var showHero: Bool?
        var showNotice: Bool?
        var noticeTitle: String?
        var noticeText: String?
        var footerText: String?
        var festivalEnabled: Bool?
        var festivalStart: String? // "12-24"
        var festivalEnd: String?   // "12-26"
        var groups: [GroupConfig]?
        var featuredBundleIDs: [String]?
        var hiddenBundleIDs: [String]?
        var pinnedBundleIDs: [String]?
        var moduleOrder: [String]?
        var moduleOverrides: [String: ModuleOverride]?
        var decodedKeys: Set<String> = []
        enum CodingKeys: String, CodingKey {
            case appTitle, heroTitle, heroSubtitle, heroBadges, showHero, showNotice
            case noticeTitle, noticeText, footerText
            case festivalEnabled, festivalStart, festivalEnd, groups
            case featuredBundleIDs, hiddenBundleIDs, pinnedBundleIDs, moduleOrder, moduleOverrides
        }
    }
    struct GroupConfig: Codable {
        var id: String
        var title: String?
        var subtitle: String?
        var visible: Bool?
        var drawer: Bool?
        var defaultExpanded: Bool?
        var order: Int?
        enum CodingKeys: String, CodingKey { case id, title, subtitle, visible, drawer, defaultExpanded, order }
    }
    struct ModuleOverride: Codable {
        var title: String?
        var subtitle: String?
        var capabilities: [String]?
        var visible: Bool?
        enum CodingKeys: String, CodingKey { case title, subtitle, capabilities, visible }
    }
    struct AuthorConfig: Codable {
        var name: String?
        var wechat: String?
        var repoURL: String?
        var decodedKeys: Set<String> = []
        enum CodingKeys: String, CodingKey { case name, wechat, repoURL }
    }
    struct FeaturesConfig: Codable {
        var showSettings: Bool?
        var showAbout: Bool?
        var showHotUpdate: Bool?
        var showAnnouncementOnHome: Bool?
        var decodedKeys: Set<String> = []
        enum CodingKeys: String, CodingKey { case showSettings, showAbout, showHotUpdate, showAnnouncementOnHome }
    }
    struct ExperimentConfig: Codable {
        var excludeKeySubstrings: [String]?
        var extraKeys: [String]?
        var decodedKeys: Set<String> = []
        enum CodingKeys: String, CodingKey { case excludeKeySubstrings, extraKeys }
    }
}

// MARK: - 热更新解码容错
// 远程 config 是手写 JSON：单个字段缺失/类型写错（version 写成 "17"、
// showHero 写成 "true"、数组/字典里混入坏元素）不应让整份配置解码失败。
// 逐字段 lossy 解码，坏字段记为无效（不在 decodedKeys 里）；refresh 时
// 无效/缺失字段回退旧配置值，其余有效字段照常更新。显式 null 是有效清空，不回退。
// 顶层不是 JSON 对象 / JSON 本身损坏仍抛错，refresh 保留旧配置与旧缓存。

/// Int 容错：接受 17、17.0、"17"
private struct FlexibleInt: Decodable {
    let value: Int
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let i = try? c.decode(Int.self) { value = i; return }
        if let d = try? c.decode(Double.self), let i = Int(exactly: d) { value = i; return }
        if let s = try? c.decode(String.self) {
            let t = s.trimmingCharacters(in: .whitespaces)
            if let i = Int(t) ?? Double(t).flatMap({ Int(exactly: $0) }) { value = i; return }
        }
        throw DecodingError.typeMismatch(Int.self, .init(codingPath: decoder.codingPath, debugDescription: "不是整数"))
    }
}

/// Bool 容错：接受 true、1/0、"true"/"false"/"1"/"0"
private struct FlexibleBool: Decodable {
    let value: Bool
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let b = try? c.decode(Bool.self) { value = b; return }
        if let i = try? c.decode(Int.self), i == 0 || i == 1 { value = i == 1; return }
        if let s = try? c.decode(String.self) {
            switch s.trimmingCharacters(in: .whitespaces).lowercased() {
            case "true", "1": value = true; return
            case "false", "0": value = false; return
            default: break
            }
        }
        throw DecodingError.typeMismatch(Bool.self, .init(codingPath: decoder.codingPath, debugDescription: "不是布尔值"))
    }
}

/// String 容错：接受字符串与数字（数字转其文本）；布尔/对象/数组视为类型错
private struct FlexibleString: Decodable {
    let value: String
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) { value = s; return }
        if let i = try? c.decode(Int.self) { value = String(i); return }
        if let d = try? c.decode(Double.self) { value = Int(exactly: d).map { String($0) } ?? String(d); return }
        throw DecodingError.typeMismatch(String.self, .init(codingPath: decoder.codingPath, debugDescription: "不是字符串"))
    }
}

/// 数组容错：坏元素跳过，其余保留；字段本身不是数组仍抛错（由调用方记为无效）
private struct LossyArray<Element: Decodable>: Decodable {
    let elements: [Element]
    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        var result: [Element] = []
        while !c.isAtEnd {
            if let element = try c.decode(LossyElement<Element>.self).value { result.append(element) }
        }
        elements = result
    }
    private struct LossyElement<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? decoder.singleValueContainer().decode(T.self) }
    }
}

/// 字典容错：值类型错的条目跳过，其余保留；字段本身不是对象仍抛错
private struct LossyDictionary<Value: Decodable>: Decodable {
    let dictionary: [String: Value]
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        var result: [String: Value] = [:]
        for key in c.allKeys {
            if let v = try? c.decode(Value.self, forKey: key) { result[key.stringValue] = v }
        }
        dictionary = result
    }
    private struct AnyCodingKey: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
    }
}

private extension KeyedDecodingContainer {
    /// 缺失 -> (nil, false)；显式 null -> (nil, true) 有效清空；类型错 -> (nil, false)
    func lossy<T: Decodable>(_ type: T.Type, forKey key: Key) -> (value: T?, isValid: Bool) {
        guard contains(key) else { return (nil, false) }
        if (try? decodeNil(forKey: key)) == true { return (nil, true) }
        do { return (try decode(type, forKey: key), true) } catch { return (nil, false) }
    }
    func lossyInt(forKey key: Key) -> (value: Int?, isValid: Bool) {
        let r = lossy(FlexibleInt.self, forKey: key); return (r.value?.value, r.isValid)
    }
    func lossyBool(forKey key: Key) -> (value: Bool?, isValid: Bool) {
        let r = lossy(FlexibleBool.self, forKey: key); return (r.value?.value, r.isValid)
    }
    func lossyString(forKey key: Key) -> (value: String?, isValid: Bool) {
        let r = lossy(FlexibleString.self, forKey: key); return (r.value?.value, r.isValid)
    }
    func lossyStrings(forKey key: Key) -> (value: [String]?, isValid: Bool) {
        let r = lossy(LossyArray<FlexibleString>.self, forKey: key)
        return (r.value?.elements.map(\.value), r.isValid)
    }
    func lossyArray<Element: Decodable>(_ type: Element.Type, forKey key: Key) -> (value: [Element]?, isValid: Bool) {
        let r = lossy(LossyArray<Element>.self, forKey: key); return (r.value?.elements, r.isValid)
    }
    func lossyDictionary<Value: Decodable>(_ type: Value.Type, forKey key: Key) -> (value: [String: Value]?, isValid: Bool) {
        let r = lossy(LossyDictionary<Value>.self, forKey: key); return (r.value?.dictionary, r.isValid)
    }
}

extension RemoteConfig {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var valid: Set<String> = []
        func track<T>(_ result: (value: T?, isValid: Bool), _ key: CodingKeys) -> T? {
            if result.isValid { valid.insert(key.stringValue) }
            return result.value
        }
        version = track(c.lossyInt(forKey: .version), .version) ?? 0
        announcement = track(c.lossyString(forKey: .announcement), .announcement)
        experimentKeys = track(c.lossyStrings(forKey: .experimentKeys), .experimentKeys)
        extraApps = track(c.lossyArray(RemoteApp.self, forKey: .extraApps), .extraApps)
        appSchemes = track(c.lossyDictionary(AppScheme.self, forKey: .appSchemes), .appSchemes)
        ui = track(c.lossy(UIConfig.self, forKey: .ui), .ui)
        author = track(c.lossy(AuthorConfig.self, forKey: .author), .author)
        features = track(c.lossy(FeaturesConfig.self, forKey: .features), .features)
        experiment = track(c.lossy(ExperimentConfig.self, forKey: .experiment), .experiment)
        iconURLs = track(c.lossyDictionary(String.self, forKey: .iconURLs), .iconURLs)
        decodedKeys = valid
    }
    /// 与旧配置合并：缺失/类型错字段保留旧值，有效字段（含显式 null 清空）用新值；
    /// ui/author/features/experiment 逐子字段合并，数组/字典整体替换（删条目可生效）。
    func merging(over old: RemoteConfig?) -> RemoteConfig {
        guard let old else { return self }
        var r = self
        let valid = decodedKeys
        func pick<T>(_ key: String, _ new: T?, _ oldValue: T?) -> T? { valid.contains(key) ? new : oldValue }
        r.version = valid.contains("version") ? version : old.version
        r.announcement = pick("announcement", announcement, old.announcement)
        r.experimentKeys = pick("experimentKeys", experimentKeys, old.experimentKeys)
        r.extraApps = pick("extraApps", extraApps, old.extraApps)
        r.appSchemes = pick("appSchemes", appSchemes, old.appSchemes)
        r.ui = pick("ui", ui, old.ui)
        if valid.contains("ui"), let newUI = ui, let oldUI = old.ui { r.ui = newUI.merging(over: oldUI) }
        r.author = pick("author", author, old.author)
        if valid.contains("author"), let newAuthor = author, let oldAuthor = old.author { r.author = newAuthor.merging(over: oldAuthor) }
        r.features = pick("features", features, old.features)
        if valid.contains("features"), let newFeatures = features, let oldFeatures = old.features { r.features = newFeatures.merging(over: oldFeatures) }
        r.experiment = pick("experiment", experiment, old.experiment)
        if valid.contains("experiment"), let newExperiment = experiment, let oldExperiment = old.experiment { r.experiment = newExperiment.merging(over: oldExperiment) }
        r.iconURLs = pick("iconURLs", iconURLs, old.iconURLs)
        r.decodedKeys = decodedKeys.union(old.decodedKeys)
        return r
    }
}

extension RemoteConfig.RemoteApp {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // 必填字段缺失/类型错/为空：抛错，由 LossyArray 跳过该条目，不拖垮整个数组
        guard let name = c.lossyString(forKey: .name).value, !name.isEmpty,
              let bundleID = c.lossyString(forKey: .bundleID).value, !bundleID.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "extraApps 条目缺 name/bundleID"))
        }
        self.name = name
        self.bundleID = bundleID
    }
}

extension RemoteConfig.AppScheme {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.lossyString(forKey: .name).value
        status = c.lossyString(forKey: .status).value
        group = c.lossyString(forKey: .group).value
        category = c.lossyString(forKey: .category).value
        note = c.lossyString(forKey: .note).value
        keys = c.lossyStrings(forKey: .keys).value
    }
}

extension RemoteConfig.UIConfig {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var valid: Set<String> = []
        func track<T>(_ result: (value: T?, isValid: Bool), _ key: CodingKeys) -> T? {
            if result.isValid { valid.insert(key.stringValue) }
            return result.value
        }
        appTitle = track(c.lossyString(forKey: .appTitle), .appTitle)
        heroTitle = track(c.lossyString(forKey: .heroTitle), .heroTitle)
        heroSubtitle = track(c.lossyString(forKey: .heroSubtitle), .heroSubtitle)
        heroBadges = track(c.lossyStrings(forKey: .heroBadges), .heroBadges)
        showHero = track(c.lossyBool(forKey: .showHero), .showHero)
        showNotice = track(c.lossyBool(forKey: .showNotice), .showNotice)
        noticeTitle = track(c.lossyString(forKey: .noticeTitle), .noticeTitle)
        noticeText = track(c.lossyString(forKey: .noticeText), .noticeText)
        footerText = track(c.lossyString(forKey: .footerText), .footerText)
        festivalEnabled = track(c.lossyBool(forKey: .festivalEnabled), .festivalEnabled)
        festivalStart = track(c.lossyString(forKey: .festivalStart), .festivalStart)
        festivalEnd = track(c.lossyString(forKey: .festivalEnd), .festivalEnd)
        groups = track(c.lossyArray(RemoteConfig.GroupConfig.self, forKey: .groups), .groups)
        featuredBundleIDs = track(c.lossyStrings(forKey: .featuredBundleIDs), .featuredBundleIDs)
        hiddenBundleIDs = track(c.lossyStrings(forKey: .hiddenBundleIDs), .hiddenBundleIDs)
        pinnedBundleIDs = track(c.lossyStrings(forKey: .pinnedBundleIDs), .pinnedBundleIDs)
        moduleOrder = track(c.lossyStrings(forKey: .moduleOrder), .moduleOrder)
        moduleOverrides = track(c.lossyDictionary(RemoteConfig.ModuleOverride.self, forKey: .moduleOverrides), .moduleOverrides)
        decodedKeys = valid
    }
    func merging(over old: RemoteConfig.UIConfig) -> RemoteConfig.UIConfig {
        var r = self
        let valid = decodedKeys
        func pick<T>(_ key: String, _ new: T?, _ oldValue: T?) -> T? { valid.contains(key) ? new : oldValue }
        r.appTitle = pick("appTitle", appTitle, old.appTitle)
        r.heroTitle = pick("heroTitle", heroTitle, old.heroTitle)
        r.heroSubtitle = pick("heroSubtitle", heroSubtitle, old.heroSubtitle)
        r.heroBadges = pick("heroBadges", heroBadges, old.heroBadges)
        r.showHero = pick("showHero", showHero, old.showHero)
        r.showNotice = pick("showNotice", showNotice, old.showNotice)
        r.noticeTitle = pick("noticeTitle", noticeTitle, old.noticeTitle)
        r.noticeText = pick("noticeText", noticeText, old.noticeText)
        r.footerText = pick("footerText", footerText, old.footerText)
        r.festivalEnabled = pick("festivalEnabled", festivalEnabled, old.festivalEnabled)
        r.festivalStart = pick("festivalStart", festivalStart, old.festivalStart)
        r.festivalEnd = pick("festivalEnd", festivalEnd, old.festivalEnd)
        r.groups = pick("groups", groups, old.groups)
        r.featuredBundleIDs = pick("featuredBundleIDs", featuredBundleIDs, old.featuredBundleIDs)
        r.hiddenBundleIDs = pick("hiddenBundleIDs", hiddenBundleIDs, old.hiddenBundleIDs)
        r.pinnedBundleIDs = pick("pinnedBundleIDs", pinnedBundleIDs, old.pinnedBundleIDs)
        r.moduleOrder = pick("moduleOrder", moduleOrder, old.moduleOrder)
        r.moduleOverrides = pick("moduleOverrides", moduleOverrides, old.moduleOverrides)
        r.decodedKeys = decodedKeys.union(old.decodedKeys)
        return r
    }
}

extension RemoteConfig.GroupConfig {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = c.lossyString(forKey: .id).value, !id.isEmpty else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "groups 条目缺 id"))
        }
        self.id = id
        title = c.lossyString(forKey: .title).value
        subtitle = c.lossyString(forKey: .subtitle).value
        visible = c.lossyBool(forKey: .visible).value
        drawer = c.lossyBool(forKey: .drawer).value
        defaultExpanded = c.lossyBool(forKey: .defaultExpanded).value
        order = c.lossyInt(forKey: .order).value
    }
}

extension RemoteConfig.ModuleOverride {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = c.lossyString(forKey: .title).value
        subtitle = c.lossyString(forKey: .subtitle).value
        capabilities = c.lossyStrings(forKey: .capabilities).value
        visible = c.lossyBool(forKey: .visible).value
    }
}

extension RemoteConfig.AuthorConfig {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var valid: Set<String> = []
        func track<T>(_ result: (value: T?, isValid: Bool), _ key: CodingKeys) -> T? {
            if result.isValid { valid.insert(key.stringValue) }
            return result.value
        }
        name = track(c.lossyString(forKey: .name), .name)
        wechat = track(c.lossyString(forKey: .wechat), .wechat)
        repoURL = track(c.lossyString(forKey: .repoURL), .repoURL)
        decodedKeys = valid
    }
    func merging(over old: RemoteConfig.AuthorConfig) -> RemoteConfig.AuthorConfig {
        var r = self
        let valid = decodedKeys
        func pick<T>(_ key: String, _ new: T?, _ oldValue: T?) -> T? { valid.contains(key) ? new : oldValue }
        r.name = pick("name", name, old.name)
        r.wechat = pick("wechat", wechat, old.wechat)
        r.repoURL = pick("repoURL", repoURL, old.repoURL)
        r.decodedKeys = decodedKeys.union(old.decodedKeys)
        return r
    }
}

extension RemoteConfig.FeaturesConfig {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var valid: Set<String> = []
        func track<T>(_ result: (value: T?, isValid: Bool), _ key: CodingKeys) -> T? {
            if result.isValid { valid.insert(key.stringValue) }
            return result.value
        }
        showSettings = track(c.lossyBool(forKey: .showSettings), .showSettings)
        showAbout = track(c.lossyBool(forKey: .showAbout), .showAbout)
        showHotUpdate = track(c.lossyBool(forKey: .showHotUpdate), .showHotUpdate)
        showAnnouncementOnHome = track(c.lossyBool(forKey: .showAnnouncementOnHome), .showAnnouncementOnHome)
        decodedKeys = valid
    }
    func merging(over old: RemoteConfig.FeaturesConfig) -> RemoteConfig.FeaturesConfig {
        var r = self
        let valid = decodedKeys
        func pick<T>(_ key: String, _ new: T?, _ oldValue: T?) -> T? { valid.contains(key) ? new : oldValue }
        r.showSettings = pick("showSettings", showSettings, old.showSettings)
        r.showAbout = pick("showAbout", showAbout, old.showAbout)
        r.showHotUpdate = pick("showHotUpdate", showHotUpdate, old.showHotUpdate)
        r.showAnnouncementOnHome = pick("showAnnouncementOnHome", showAnnouncementOnHome, old.showAnnouncementOnHome)
        r.decodedKeys = decodedKeys.union(old.decodedKeys)
        return r
    }
}

extension RemoteConfig.ExperimentConfig {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        var valid: Set<String> = []
        func track<T>(_ result: (value: T?, isValid: Bool), _ key: CodingKeys) -> T? {
            if result.isValid { valid.insert(key.stringValue) }
            return result.value
        }
        excludeKeySubstrings = track(c.lossyStrings(forKey: .excludeKeySubstrings), .excludeKeySubstrings)
        extraKeys = track(c.lossyStrings(forKey: .extraKeys), .extraKeys)
        decodedKeys = valid
    }
    func merging(over old: RemoteConfig.ExperimentConfig) -> RemoteConfig.ExperimentConfig {
        var r = self
        let valid = decodedKeys
        func pick<T>(_ key: String, _ new: T?, _ oldValue: T?) -> T? { valid.contains(key) ? new : oldValue }
        r.excludeKeySubstrings = pick("excludeKeySubstrings", excludeKeySubstrings, old.excludeKeySubstrings)
        r.extraKeys = pick("extraKeys", extraKeys, old.extraKeys)
        r.decodedKeys = decodedKeys.union(old.decodedKeys)
        return r
    }
}

final class HotUpdateStore: ObservableObject {
    static let shared = HotUpdateStore()
    @Published var config: RemoteConfig?
    @Published var status: String = "未检查"
    /// 清缓存代次：清理后在途 refresh 的结果作废，不得回填内存/磁盘配置。
    private var generation = 0
    /// refresh 序号：只认最后发起的那次结果，先发起后完成的旧结果丢弃，
    /// 防同版 config 两次拉取内容不同时旧的覆盖新的（新公告被吞/旧的复弹）。
    private var refreshSequence = 0
    private let url = URL(string: "https://raw.githubusercontent.com/xiaotong123520/blzs/main/config.json")
    private var cacheURL: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("remote-config.json")
    }
    init() {
        if let cacheURL, let data = try? Data(contentsOf: cacheURL),
           let cfg = try? JSONDecoder().decode(RemoteConfig.self, from: data) { config = cfg }
    }
    @MainActor func refresh() async {
        let gen = generation
        refreshSequence += 1
        let seq = refreshSequence
        guard let url else { status = "热更新失败：远程配置地址无效"; return }
        status = "检查中…"
        do {
            var req = URLRequest(url: url); req.cachePolicy = .reloadIgnoringLocalCacheData
            // 公告判定等 refresh 落定，请求挂死不能把判定无限推迟。
            req.timeoutInterval = 20
            let (data, response) = try await URLSession.shared.data(for: req)
            // 非 200（如 404/5xx 错误页）不解析、不写缓存，保留旧 config 与旧缓存
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                let code = (response as? HTTPURLResponse)?.statusCode
                throw NSError(domain: "HotUpdate", code: code ?? -1, userInfo: [
                    NSLocalizedDescriptionKey: code.map { "HTTP \($0)" } ?? "非 HTTP 响应"
                ])
            }
            // 逐字段容错解码后与旧配置合并：缺失/类型错字段保留旧值，有效字段照常更新；
            // 顶层损坏在此抛错，走 catch 保留旧 config 与旧缓存不动。
            let cfg = try JSONDecoder().decode(RemoteConfig.self, from: data).merging(over: config)
            guard seq == refreshSequence else { return } // 已有更新的 refresh，本次旧结果丢弃
            guard gen == generation else { return } // 已清缓存：丢弃在途结果，不回填
            // 版本单调校验：防回滚/坏配置覆盖已缓存的较新配置（同版允许刷新）。
            if let current = config, cfg.version < current.version {
                status = "已忽略旧版远程配置 v\(cfg.version)（当前 v\(current.version)）"
                return
            }
            config = cfg
            // 缓存写合并后的配置而非原始 data：坏字段已回退旧值，重启后不丢；
            // 编码失败则保留旧缓存，不拿坏原始数据覆盖。
            if let cacheURL, let encoded = try? JSONEncoder().encode(cfg) { try? encoded.write(to: cacheURL) }
            status = "已更新到远程配置 v\(cfg.version)"
        } catch {
            // 取消不算失败：不报失败状态（调用方据 Task.isCancelled
            // 不解锁公告判定，回首页 .task 重跑 refresh 后再判定）。
            if error is CancellationError || (error as? URLError)?.code == .cancelled || Task.isCancelled {
                return
            }
            guard seq == refreshSequence else { return }
            guard gen == generation else { return }
            status = "热更新失败：\(error.localizedDescription)"
        }
    }
    /// 清理缓存：内存配置 + 状态 + 磁盘 remote-config.json 一并清，
    /// 界面立即回退内置默认，不等重启；下次 refresh/启动再拉取。不动备份与设置。
    @MainActor func clearCachedConfig() {
        generation += 1
        config = nil
        status = "未检查"
        if let cacheURL { try? FileManager.default.removeItem(at: cacheURL) }
    }
    func scheme(for bundleID: String?) -> RemoteConfig.AppScheme? {
        guard let bundleID else { return nil }
        return config?.appSchemes?[bundleID]
    }
    /// 远程方案键 + 全局实验键（冲突键过滤在 ProbeStore 做）
    func remoteKeys(for bundleID: String) -> [String] {
        (config?.experimentKeys ?? []) + (config?.experiment?.extraKeys ?? [])
            + (scheme(for: bundleID)?.keys ?? [])
    }
    var ui: RemoteConfig.UIConfig? { config?.ui }
    func groupConfig(_ id: String) -> RemoteConfig.GroupConfig? {
        config?.ui?.groups?.first { $0.id == id }
    }
    func moduleOverride(_ id: String) -> RemoteConfig.ModuleOverride? {
        config?.ui?.moduleOverrides?[id]
    }
    func iconURL(for bundleID: String?) -> String? { guard let bundleID else { return nil }; return config?.iconURLs?[bundleID] }
    var excludeKeySubstrings: [String] { config?.experiment?.excludeKeySubstrings ?? [] }
    var extraProbeApps: [ProbeApp] {
        (config?.extraApps ?? []).filter { extra in
            !ProbeCatalog.verifiedApps.contains { $0.bundleID == extra.bundleID }
                && !ProbeCatalog.apps.contains { $0.bundleID == extra.bundleID }
        }.map {
            ProbeApp(name: $0.name, bundleID: $0.bundleID, bundleIDSource: .publicList,
                     priority: .normal, scanHint: "远程热更新新增")
        }
    }
}

struct HotUpdateSection: View {
    @ObservedObject var store = HotUpdateStore.shared
    var body: some View {
        Section(GL("热更新")) {
            if let a = store.config?.announcement { Text(a).font(.footnote) }
            LabeledContent(GL("远程配置"), value: store.status)
            Button(GL("立即检查热更新")) { Task { await store.refresh() } }
            Text(GL("全部配置化热更新：分组抽屉、文案、顺序、显隐、App 列表、实验键与方案改 config 即可生效，不用重装；只有全新原生机制才需新包。"))
                .font(.footnote).foregroundStyle(.secondary)
        }
        .task { await store.refresh() }
    }
}
