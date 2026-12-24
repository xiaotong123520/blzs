# 官方适配代码研究（液态玻璃）

作者 Tong · 微信 CintaLt · GPL-3.0-or-later

## 结论
官方适配不是注入代码，而是软件商自己在客户端里预埋液态玻璃渲染，
用本地灰度/实验配置开关门控。玻璃助手只改目标 App 本地配置：
定位容器 → 校验身份 → 只改目标键 → 备份 → 事务写入/回读/回滚 → 还原只合并目标键。

## 各家规律（已验证模块推导）
- 腾讯（微信/QQ/企业微信）：clicfg_ios26_*_enabled、UnitedConfig、LegacyUIKitAppearanceForceEnabled
- 字节（TikTok）：AWEStorage/ab 配置，*_liquid_glass_enabled
- 阿里（淘宝）：orange 配置，系统底栏开关
- Meta（IG/FB/Messenger）：mc_overrides 本地灰度覆盖
- Google（YouTube）：coldConfig 实验标志
- B站：dd.adaptive_layout.enabled + 机型白名单
- 大众点评：enable_home_liquid_tabbar（Halo 配置）
- 小红书：ios_*_liquid_glass_adapter / _adapt_enable 页面级适配键群
- 微博：WBAB AB 缓存；京东：JDTheme 三文件联动；X：LiquidGlassPersistedGate

## 未适配 App
无公开已验证键（如网易云）。自写 LiquidScheme 按上述规律推导候选键，
排除 tabbar/redesign/adaptive/solarium 冲突键（盖住底部播放栏），
方案经热更新 config.json 下发，实验未保证生效。
