import Foundation

// 自写液态方案代码：没有公开键的 App（如网易云未实现液态），
// 按命名规律自己生成候选方案键，不抄任何闭源代码。
// 规则：只生成纯 liquid_glass / glass / duo / foldable 命名，
// 一律排除 tabbar/redesign/adaptive/solarium 冲突键（会盖住底部播放栏）。
// 全部是实验猜测，未保证生效；写前备份、回读校验、可还原（ProbeStore）。
enum LiquidScheme {
    /// 通用液态命名词干
    static let stems = [
        "liquid_glass", "liquidGlass", "glass_effect", "glassEffect",
        "duo_glass", "foldable_glass", "ios26_glass", "ios27_glass"
    ]
    /// 开关后缀/前缀组合
    static func variants(_ stem: String) -> [String] {
        [stem, "\(stem)_enabled", "\(stem)Enabled", "enable_\(stem)",
         "\(stem)_enable", "is_\(stem)_enabled", "\(stem)_on", "use_\(stem)"]
    }
    /// 从 Bundle ID 提取品牌词，如 com.netease.cloudmusic -> netease/cloudmusic
    static func brandTokens(_ bundle: String) -> [String] {
        let skip: Set<String> = ["com", "cn", "net", "org", "io", "app", "ios", "iphone", "mobile", "client"]
        return bundle.lowercased().split(separator: ".").map(String.init)
            .filter { !skip.contains($0) && $0.count > 2 }
    }
    /// 为某个 App 生成自写方案键（去重、过滤冲突键）
    static func keys(for bundle: String) -> [String] {
        var out: [String] = []
        for stem in stems { out += variants(stem) }
        for token in brandTokens(bundle) {
            out += ["\(token)_liquid_glass", "\(token)_liquid_glass_enabled",
                    "\(token)_glass_effect", "\(token)_duo_glass",
                    "enable_\(token)_liquid_glass"]
        }
        // 音乐类悬浮播放栏专用命名（不含 tabbar，避免点不开）
        if ProbeStore.floatingPlayerBundleIDs.contains(bundle) {
            out += ["player_liquid_glass", "mini_player_glass", "floating_player_glass",
                    "music_liquid_glass", "now_playing_glass", "playback_bar_glass"]
        }
        var seen = Set<String>()
        return out.filter { !ProbeStore.isConflictKey($0) && seen.insert($0).inserted }
    }
}
