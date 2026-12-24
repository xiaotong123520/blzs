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
        out += patternKeys(bundle: bundle)
        out += vendorKeys(bundle: bundle)
        out += officialFamilyKeys(bundle: bundle)
        var seen = Set<String>()
        return out.filter { !ProbeStore.isConflictKey($0) && seen.insert($0).inserted }
    }

    /// 按已有适配方案的命名规律泛化（方法来自已验证模块，键名是自写猜测）：
    /// 微信 clicfg_ios26_*_enabled、B站 dd.*.enabled、点评 enable_home_*、
    /// 小红书 ios_*_liquid_glass_adapter/_adapt_enable、TikTok *_liquid_glass_enabled、
    /// X *LiquidGlass*PersistedGate、企业微信 *LegacyUIKitAppearanceForceEnabled。
    static func patternKeys(bundle: String) -> [String] {
        var out = [
            "clicfg_ios26_liquid_glass_enabled", "clicfg_ios27_liquid_glass_enabled",
            "clicfg_liquid_glass_enabled", "dd.liquid_glass.enabled", "dd.glass.enabled",
            "enable_home_liquid_glass", "enable_home_glass", "home_liquid_glass_enabled",
            "ios_liquid_glass_adapter", "ios_liquid_glass_adapter_enable",
            "ios_liquid_glass_adapt_enable", "ios_duo_glass_enable",
            "ios_glass_adapter_enable", "liquid_glass_adapter_enable",
            "LiquidGlassPersistedGate", "liquidGlassPersistedGate",
            "LegacyUIKitAppearanceForceEnabled", "UIKitAppearanceForceEnabled",
            "tux_liquid_glass_enabled", "ttk_liquid_glass_enabled",
            "glassGate", "glassUI", "liquidGlassGate",
            "feature_liquid_glass_enabled", "ab_liquid_glass_enabled",
            "experiment_liquid_glass_enabled", "gray_liquid_glass_enabled"
        ]
        for token in brandTokens(bundle) {
            out += ["ios_\(token)_liquid_glass_adapter", "ios_\(token)_liquid_glass_enable",
                    "\(token).liquid_glass.enabled", "\(token)_home_liquid_glass",
                    "enable_\(token)_home_liquid_glass"]
        }
        return out
    }

    /// 软件商自己适配代码的命名规律推导：
    /// 腾讯 clicfg_/UnitedConfig、字节 AWEStorage/ab、Meta mc_overrides、
    /// 阿里 orange、XHS ios_*_adapter、Google coldConfig、点评 enable_home_*。
    /// 只推导键名模板，不抄软件商代码。
    static func vendorKeys(bundle: String) -> [String] {
        var out = [
            "enableLiquidGlass", "isLiquidGlassEnabled", "useLiquidGlass",
            "enableGlassEffect", "liquidGlassEnable", "glassEffectEnabled",
            "mc_liquid_glass_enabled", "mobileconfig_liquid_glass",
            "cold_config_liquid_glass", "coldConfigLiquidGlass",
            "orange_liquid_glass_enabled", "ab_liquid_glass", "awe_liquid_glass_enabled",
            "united_config_liquid_glass", "clicfg_liquid_glass",
            "ios26_liquid_glass_adapter_enable", "ios27_liquid_glass_adapter_enable"
        ]
        for token in brandTokens(bundle) {
            out += ["\(token).liquid_glass", "\(token).glass.enabled",
                    "com.\(token).liquid_glass_enabled", "\(token)_clicfg_liquid_glass_enabled"]
        }
        return out
    }

    /// 所有官方适配家族推导（方法来自已验证模块，键名自写猜测）：
    /// 腾讯 clicfg/UnitedConfig、字节 AWE/ab、阿里 orange、Meta mc、
    /// Google coldConfig、B站 dd.、点评 enable_home_、XHS ios_adapter、
    /// 微博 WBAB、京东 JDTheme、X PersistedGate、企业微信 LegacyForce。
    static func officialFamilyKeys(bundle: String) -> [String] {
        var out = [
            "wbab_liquid_glass_enabled", "WBABLiquidGlassEnabled",
            "jd_liquid_glass_enabled", "JDThemeLiquidGlassEnabled",
            "halo_liquid_glass_enabled", "enable_halo_liquid_glass",
            "ios_home_liquid_glass_adapter", "ios_search_liquid_glass_adapter",
            "ios_profile_liquid_glass_adapter", "ios_detail_liquid_glass_adapter",
            "ios_im_liquid_glass_enable", "ios_live_liquid_glass_enable",
            "dd.liquid_glass", "dd.glass_effect.enabled",
            "mc_overrides_liquid_glass", "ig_liquid_glass_enabled",
            "fb_liquid_glass_enabled", "yt_liquid_glass_enabled",
            "youtube_liquid_glass_enabled", "coldconfig_liquid_glass_enabled"
        ]
        for token in brandTokens(bundle) {
            out += ["\(token)_wbab_liquid_glass", "\(token)_halo_liquid_glass",
                    "\(token)_orange_liquid_glass", "\(token)_awe_liquid_glass",
                    "\(token)_mc_liquid_glass", "\(token)_cold_liquid_glass"]
        }
        return out
    }
}
