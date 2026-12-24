# 实现与验证记录

支持 QQ、B 站国内版／国际版、TikTok、Instagram、Facebook、WeChat、X、京东、微博与淘宝液态玻璃的独立 iOS 工具，基于 [WCDuoGlass](https://github.com/PIE-xu/WCDuoGlass) 修改，提供 GPL-3.0-or-later 源码。跨应用访问同时接入 worse_query 与 hotd0g；hotd0g 接入参考 [WQ Files](https://github.com/kolbicz/WQFiles)。微博实验键来自作者 QQ1828848182 的仓库 [WBDuoGlass](https://github.com/QQ1828848182/WBDuoGlass)（GPL-3.0，提交 `bf63d63`）。

## 使用

界面支持简体中文、繁体中文、英语、日语和韩语，默认按系统首选语言顺序匹配，不匹配时使用英语。首页右上角的齿轮按钮可打开设置，选择“跟随系统”或指定语言。手动切换立即生效，重启后继续保留。切换语言不会重建应用模块或触发目标 App 的配置写入。历史操作日志保留记录时的语言。

首次使用会显示“严禁倒卖，谁倒卖死全家”提示。等待十秒后，“确定”按钮才会启用；确认前无法操作首页。确认状态保存在本地，后续启动与覆盖升级不再重复提示。

1. 使用保留原 App Groups 权限的方式重签并安装 IPA（App Group 供 worse_query 使用；没有它时自动尝试 hotd0g）。
2. 从后台完全退出需要设置的应用。
3. 首页选择应用，设置开关。QQ、WeChat、X 分别选择对应账号或账号缓存；京东、微博和淘宝作用于当前安装。
4. 重新打开对应 App。QQ 需使用普通模式与默认主题。

显示名由“QQ玻璃助手”改为“玻璃助手”。Bundle ID 继续使用 `com.ssdsl.qqglasshelper`，使用相同签名身份和应用标识覆盖升级可以保留上一版 QQ 备份。不要先卸载旧版。

## 跨应用访问：worse_query + hotd0g

- 默认“自动”：先尝试 worse_query；它授权失败时自动回退 hotd0g。当前系统已修补 worse_query、或签名没有可用 App Group 时，直接使用 hotd0g。
- worse_query 仍原样保留，适用于 iOS 26 至 iOS 27.3 beta 1，并需要 App Group。Apple 在 iOS 27.3 beta 2 起修补了它，本工具会识别该构建并切到 hotd0g。
- hotd0g 来自 Simon Münch（lostfnm），本工程移植自 WQ Files 的 `WQHotdog`。它不要求专用 entitlement；侧载签名里的 `application-identifier` 需要与实际 Bundle ID 一致。iOS 18 和 iOS 27 上通常还需要一枚本地 FileProvider 书签。
- 任一应用的“连接与签名设置”都提供“访问方式”选择：自动、优先 hotd0g、仅 worse_query（worse_query 不可用时隐藏并视为自动）。选择“优先 hotd0g”或缺少 worse_query 时会立即测试一次，并显示真实结果。
- “hotd0g 本地载体”可选择“我的 iPhone”或其他文件提供方中的文件夹。本工具只保存系统提供的 FileProvider 书签，不读取、复制或修改所选文件夹。开启 iCloud 云盘时，程序会先自动寻找可用书签；关闭时手动选择一次即可。选中后会自动测试 hotd0g，也提供独立测试按钮。
- hotd0g 的授权可覆盖 `/private/var/mobile`、Containers、Media 与 Library 下可达内容；本工具管理的 App 数据容器都在 `/private/var/mobile/Containers/Data/Application` 内。若 Shortcuts 服务长时间不响应或返回 4097，请重启设备后再试。
- 设置页会显示 worse_query、App Group、hotd0g 载体与服务状态，并可在“访问诊断日志”里复制诊断信息。访问日志仅保存在内存中，不写入目标 App 文件。

## Facebook 591.0.0

- 1.6.9 新增 Facebook。共享目录通过容器标识、目录属性或专有 adminMc 映射自动识别，无需填写固定 UUID。
- 默认开启系统原生液态玻璃底栏。只合并共享容器的 `mobileconfig/mc_overrides.json`，组 `80843:fbios_navigation_floating_tab_bar` 下的参数 `0: enable_floating_tab_bar_infra` 和 `139: use_native_tab_bar`。开启时均为 `true`，关闭时均为 `false`。
- 覆盖位于 mobileconfig 根目录，作用于当前安装的全部账号。读取并校验 `params_map_kMobileConfigAdminId.txt` 中的组名和两项参数编号，不改写服务端缓存 `.mctable` 或 `mobileconfig_qce`。
- 首次修改前保存本地覆盖基线，每次修改前保存历史副本。恢复仅合并两项原始覆盖，保留其他组与同组其他灰度的当前值。原先没有覆盖文件且恢复后为空时删除新建文件。
- 开关显示本地覆盖状态。Facebook 仍会执行自身设备判断，写入成功不能保证所有设备出现玻璃效果。
- SE2 iOS 26.0.1 上已在研究阶段通过 Frida 模拟 `iPhone19,7` 与 Home 键类型 `2` 验证原生 `FBNativeTabBar / UITabBar / _UILiquidLensView`。SE2 的真实 Home 键类型为 `1`，仅改沙盒仍是旧底栏。本工具不包含设备模拟。
- 操作前从后台完全退出 Facebook，完成后重新打开。签名版沿用用户指定的开发证书，使用范围与有效期受描述文件约束。

## Instagram 459.1.0

- 1.6.8 修复共享容器元数据不可读时自动发现失败。按 UUID 动态枚举共享目录，优先读取容器标识属性及可读元数据，缺失或拒绝读取时用 IG 专有映射、稳定实验组和当前主表交叉确认。明确属于其他应用的容器仍会拒绝。扫描、权限和格式错误会显示具体原因，并写入访问诊断日志。无需填写或写死某台手机的 UUID。
- 1.6.8（Build 29）已在物理 18PM、iOS 27.0.1 使用原签名账号覆盖安装。只读诊断扫描 272 个共享目录，通过目录属性唯一识别到 IG，共有一个账号配置可读，当前配置表为 `37.mctable`。未改动 IG 的覆盖文件或主表。元数据缺失、EPERM/EACCES、明确身份冲突、多个有效候选及未知配置映射的发现测试通过，现有模块回归测试全部通过。
- 在开发设备显式以 `--instagram-diagnose` 启动时，只读检查自动定位及账号解析，结果保存到助手的 `Documents/Diagnostics/Instagram.json`。正常启动不执行该诊断，不写 IG 配置。


- 默认开启系统原生液态玻璃样式 2，保留 Instagram 自制样式 1 供选择，关闭时覆盖为 0。样式 2 已在 SE2、iOS 26.0.1 实测加载系统 UITabBar 与液态透镜，拖动可切换首页和 Reels。
- 自动定位 `group.com.burbn.instagram` 的共享容器，以 `Documents/mobileconfig/<账号ID>.data` 区分账号。配置状态按本地覆盖优先、主表回退显示。
- 写入采用账号目录中的 `mc_overrides.json`，只合并稳定组 `98398:ig_ios_igds_lucent_m1` 的参数 `1: tab_bar_style: <值>`。其他组及同组其他参数均保留，不修改主表、元数据、映射和索引，不锁定文件。
- 原有参数列表会替换编号 1 的条目，原本没有该项时追加。重复目标组、重复目标参数、未知样式值和格式异常会拒绝写入。
- 每次实际写入前备份覆盖文件，首次保存修改前的目标覆盖状态。恢复时只合并原始底栏参数，保留其他灰度的后续变更。内容完全一致时还原原始文件字节，原文件不存在且恢复后没有其他配置时删除新建文件。
- 本地覆盖备份独立存放于助手 `Documents/Backups/Instagram/OriginalOverrides`，旧版 `OriginalSettings` 主表备份保持原样。新版恢复按钮对应本地覆盖机制首次修改前的状态，不改写旧版主表。
- 每次操作核对当前 `latest.idx`、主表、映射和覆盖文件，检查并发变化，写后回读，失败时回滚本次覆盖写入。按账号隔离，不创建 sessionless 覆盖。
- 为准确读取主表回退值，当前继续校验已验证的映射 `8767973142b5707a0c31028cde25d1dc`，未知映射显示不可操作。
- 本地覆盖优先级已用主表 0／覆盖 1、主表 1／覆盖 2 和冷启动实测，长期服务端刷新保留尚未完整验收。此开关只管理底栏样式。
- 1.6.7（Build 28）已在 SE2 通过 ReProvision Again 自签安装验收。助手切换样式 1 后冷启动为 `IGLiquidGlassInteractiveTabBar`，恢复后覆盖文件与修改前逐字节一致，冷启动为系统 `UITabBar` 和 `_UILiquidLensView`。关闭后冷启动为传统 `IGTabBar`，重新打开助手默认选择样式 2，开启后再次冷启动为系统原生底栏。系统底栏拖动双向切换首页与 Reels 成功。每次写入后主表、元数据、映射和索引的 SHA-256 校验均保持一致。

## QQ

- 保留用户已实机验证的 QQ 9.3.90.610 文件逻辑与当前蓝色界面。
- 以 `Documents/mmkv/<QQ号>_mmkv.UnitedConfig.storage` 识别账号。
- 灰度项为 `qq_liquid_glass_enabled_key_switch`；用户偏好项为 `qq_liquid_glass_enabled_<QQ号>`。
- 默认、夜间主题共 32 个底栏动画逐项检查，仅补不存在的文件，已有文件不覆盖。完整缓存重复检查零写入。
- 支持恢复首次修改前的两个配置键，保留其他配置后续变化。
- 延续 1.0.0 的 `Documents/Backups/OriginalSettings`，兼容已有恢复记录。

## WeChat

- 自动扫描微信容器并定位每个账号的 `mmexpt` 文件夹。当前设备的实际目录是 `Library/WechatPrivate/<账号缓存标识>/mmexpt`，其中包含 `exptappkey.cache` 和 `exptappitem.cache`。手动指定时应填写该文件夹的完整路径，支持 `/private/var/...`、`/var/...` 以及末尾带斜杠的写法。
- 沿用上游微信 8.0.81 的 `mmexpt` 缓存读写格式与两个功能。
- 液态玻璃：`clicfg_ios26_redesign_enabled`。
- Duo 搜索：`clicfg_ios_websearch_duo_new_style`。此项受微信设备适配限制，直板机可能无变化，不是开启液态玻璃的前提。
- 以不同的 `mmexpt` 目录区分账号，UI 中的短标识是缓存目录摘要，不是微信号。
- 首次开启前保存目标原始状态。关闭时有原始记录则还原；没有记录时写入 0。也提供独立恢复按钮。
- 新开关分配未占用的实验编号，共享原条目先分离，防止液态玻璃与搜索开关互相覆盖。
- 原文件备份按账号、每次操作分别存放于 `Documents/Backups/WeChat/History`；原始状态在 `Documents/Backups/WeChat/OriginalSettings`。
- 其他版本先验证缓存结构，再决定是否允许写入。文件结构兼容不等于对应微信版本一定包含该功能。

## X 12.49 / 12.53

- 已在 SE2（iPhone12,8）、iOS 26.0.1、X 12.49 build 12 验收；不需要长期 Frida 注入。
- 主开关为 `ios_liquid_glass_redesign_enabled`；第二条件是 `dummy_test1` 的特定字符串值，并非布尔值。
- 账号文件位于 `Documents/com.twitter.TFSFeatureSwitches.config/app.featureswitches.4.<账号标识>`，属于 NSKeyedArchiver 归档。
- 管理该账号 `overrideConfig.values` 中的七个布尔键及原有兼容字符串，保留服务器配置和其他覆盖项。七个布尔项开启时都显式覆盖为 true，包括主开关、`ios_liquid_glass_redesign_quick_composer_enabled`、`ios_liquid_glass_post_zoom_enabled`、`ios_liquid_glass_coverage_scroll_steps_enabled`、`ios_jetfuel_liquid_glass_enabled` 和下面两项官方高光入口条件。
- 12.53（Build 29）的官方高光入口要求 `ios_liquid_glass_tab_bar_no_highlights_enabled=true` 和 `ios_liquid_glass_tab_bar_highlights_setting_enabled=true`。旧方案第一项为 false 时可强制显示高光，却会隐藏设置入口。当前方案交给本机偏好管理实际高光。
- 当前登录账号由偏好文件的 `currentAccountID` 确认。只为当前账号更新 `Library/Preferences/com.atebits.Tweetie2.plist` 中的 `T1LiquidGlassRedesignPersistedGate`。首次为当前账号操作、从关闭状态开启或本机偏好缺失时，将 `LiquidGlassTabBarHighlightsEnabled` 初始化为布尔 false，只开放官方入口。用户可以在 X 的“设置和隐私 → 外观”内开启高光；补齐已开启的配置时保留记录过的用户选择。预设其他账号保持整个偏好文件字节不变。
- `enabled` 保留原有主开关和兼容字符串的判断。`configurationReady` 另外要求七项布尔覆盖及兼容字符串全部就绪。高光入口状态与本机高光开关分别报告，用户在 X 中关闭高光不会误报配置待补齐。刷新只读。
- 开启、关闭及原始设置恢复独立实现；关闭时将主开关设为 false，并将其他七个目标覆盖和本地高光偏好恢复到修改前的值。恢复按钮还原八个原始覆盖项及对应本地键；原本不存在的键会删除。
- X 备份独立保存于 `Documents/Backups/X`。主开关与兼容字符串使用 `archive`，高光两项使用 `highlightsArchive`，四项扩展使用 `extensionsArchive`。升级旧备份时，首次手动操作才捕获此前未管理字段的当前归档；检测不迁移。直接恢复旧备份时同样保留此前未管理字段的现值。每次写入前备份、写前检查并发变化、写后回读，第二文件失败则回滚两文件。重复开启配置完整的账号保持归档和偏好字节不变。
- 已解除 X App 版本白名单；归档格式校验、账号隔离和恢复保持不变。实际渲染取决于对应版本原生实现。
- 本机已将工具编码器生成的真实归档写回 X，撤掉 Frida 后冷启动显示玻璃底栏。手机验收验证的是 X 的文件方案；新版工具的跨沙盒授权仍使用先前已验证的上游公开接口。
- 12.53（Build 29）已观察到拖动高光、首页导航收成两个圆钮、聊天按钮图标变化和快捷回复。官方高光入口条件来自当前安装包的 `isTabBarHighlightsSettingAvailable(featureSwitches:)` 与 `tabBarSelectionStyle(featureSwitches:)` 分支核对。入口两项 true 已在 SE2 沙盒写入并冷启动读回，尚未完成外观页面的开关往返验收。未逐帧确认宣传片中的加号横向拉伸，也未单独证明四项扩展各自的视觉因果。此次工程改动使用离线事务、解档测试和 iOS 编译验证，不自动操作手机，也不保证服务端刷新和未来升级始终保留。

## 京东 16.2.0

- 已在 SE2（iPhone12,8）、iOS 26.0.1、京东 16.2.0 上验收，撤掉 Frida 后多次冷启动仍显示玻璃悬浮底栏，日常无需注入。
- `16.2.0` 是京东 App 版本，不是系统版本。京东检查 iOS 26 起的系统能力、主 Bundle 兼容模式开关，以及自己的设备性能分档；当前 SE2 分档为 1，通过检查，分档 2 被排除。
- `Library/Caches/JDUCTheme/JDThemeAssistant_currentCustomThemeInfo.plist`：`result.navType`、`result.nextNavType` 为数字 1，`result.navStyle`、`result.nextNavStyle` 为数字 0。
- `Library/Caches/JDMobileConfig/JDMobileConfigFile.plist`：`GlassEffectAdapter.Switch.enable` 必须是字符串 `"1"`；数字 1 不能通过原生字符串校验。
- 同一灰度文件的 `JDTabBar.AINavStartVersion.value` 自动使用京东用户分区 `Library/Preferences/com.360buy.jdmobile.plist` 中的 App 版本字符串。依次检查 `com.jd.kll.appVersion`、`JDFireHistoryVersionKey`、`JMAclientVersion_JMA`、`reactlastappversion`，跳过无效值，清理首尾空白；没有有效版本时停止开启，关闭与恢复仍可用。无需读取安装目录。
- `Library/Preferences/com.360buy.jdmobile.plist`：同步 `JDTabBar_theme_nextNavType` 字典中的数字 `nextNavType=1`、`nextNavStyle=0`。
- 只改主题与启动偏好不够：主题网络响应会把下一次导航写回 0。启动灰度是连续冷启动能保住玻璃的关键。开启后把 `JDMobileConfigFile.plist` 和它所在目录标为用户不可改，挡住京东下一次把整份灰度写回去。关闭或恢复原始设置时会解开。京东若先清除这个标记，或者改用另一个文件名，锁定就不起作用。
- 当前按应用安装配置，不区分账号。已解除京东 App 版本白名单，启动阈值跟随本地读取到的版本。
- 关闭时玻璃灰度为字符串 `"0"`，版本阈值为 `"0.0.0"`，主题与启动偏好回到旧版数字 0。恢复按钮只还原首次备份中的目标字段，保留其他主题、灰度和偏好的后续变化。
- 原始设置与每次操作备份位于 `Documents/Backups/JD`，写前并发检查、逐文件写后回读，第二或第三文件失败则回滚已修改文件。跨沙盒授权继续调用原上游公开接口。

## 微博

- 实验键和文件位置来自作者 QQ1828848182 的仓库 [https://github.com/QQ1828848182/WBDuoGlass](https://github.com/QQ1828848182/WBDuoGlass)，提交 `bf63d63ebb47c8da17c17ec6e297ad12c2f16952`，许可证 GPL-3.0。本工具不引入它的访问实现，继续使用已有的容器发现和授权接口。
- 目标是 `com.sina.weibo`。全局文件 `Library/Preferences/WBAB2GlobalConfiguration.plist`，以及每个账号的 `<uid>_WBAB2Configuration.plist`。三个字符串实验一起写：`p_current_liquidGlass_tab_enable`、`p_feed_detail_dyna_bottom_bar_glass_search_enable`、`p_enable_feed_detail_glass_height`。
- `com.sina.weibo.plist` 里已经存在的 Alchemy 条目会同步成布尔值。没有这条实验时不新增，避免写出客户端不认识的结构。
- 开启后给 WBAB2 实验文件加不可改标记。关闭和恢复原始实验时解开。微博若先清除标记，锁定就不起作用。
- 恢复只处理这三个实验，保留其他配置后来的变化。备份位于 `Documents/Backups/Weibo`。
- 本地写成 true 只表示实验缓存已改。账号不在服务端灰度、或微博客户端没有画出玻璃时，界面不一定变化。需要 iOS 26 或更新系统才可能出现液态玻璃。

## 淘宝 10.69.16 / 10.70.0

- 已核对 SE2 上的淘宝 10.70.0（build 60524613）。入口仍是 `UITabBar isLiquidGlassTabBar`：系统达到 27.0.0，并且 `TBUIKitOrange DeprecatedSystemTab` 为否。
- 两份文件一起改，值都是字符串：`Documents/orange_storage/orange_config_<appKey>_<环境>_TBUIKitConfig.json`，以及同目录的 `orange_launch_configs_<appKey>_<环境>.json`。
- 开启时 `DeprecatedSystemTabV2`、`enableIPadCustomTabBar`、`enableFoldableCustomTabBar` 为 `"false"`；`enableLiquidGlassOverlayTouchPriority`、`enablePreserveSystemTabbarContainer`、`enableSystemTabBarStackedLayout` 为 `"true"`。
- 版本取自 `com.taobao.taobao4iphone.plist` 的 `orange_local_env_app_version`。已解除淘宝 App 版本白名单；仍校验内容结构，保留原有 `contentMd5` 和服务器版本号。10.69.16 / 10.70.0 已核对内容摘要校验关闭，其他版本实际加载效果需分别确认。
- 按当前安装生效，不区分淘宝账号。恢复只处理这六个键。备份位于 `Documents/Backups/Taobao`。
- 系统低于 27 时，文件即使写对，淘宝仍使用自绘底栏。助手最低系统保持 iOS 26。

## 界面与扩展

沿用原卡片、圆角与半透明底栏示意。QQ、WeChat、京东、微博和淘宝的首页入口与详情页使用对应原生 AppIcon；X 保留黑底白色 X。各应用的日志、连接设置、开关与备份分别管理。

`Sources/AppRegistry.swift` 是应用入口注册表，`GlassAppModule` 包含名称、颜色、能力描述和页面工厂。新增 App 时注册一个入口，提供其独立的 View、Model 和 Store。

所有模块的发现与读写统一经由 `GlassWorker.shared.run` 串行执行，避免跨 App 并发调用上游授权接口。发现层支持 `GlassDataContainerForBundleIdentifier`，依次尝试 LSApplicationProxy、LSApplicationWorkspace、container_query 和 inode 反查；原 `WCWeChatDataContainer` 兼容入口仍定位微信。授权统一走 `WCGrantAccess`，按访问方式选择 worse_query 或 hotd0g，释放时共用 `sandbox_extension_release`。不要在 SwiftUI 主线程直接进行目标 App 文件操作。

## 构建与验证

需要 macOS、完整 Xcode 和 XcodeGen。

```sh
./test.sh
./build.sh
```

可使用 `QQGLASS_BUILD_ROOT` 指定构建目录、`QQGLASS_IPA_OUTPUT` 指定输出 IPA。Release 构建目标是 iPhone arm64，最低 iOS 26.0。

测试只使用临时文件和授权接口替身，不运行上游访问实现：

- QQ：MMKV CRC 校验、按账号开关与恢复、已有动画保持不变、重复修复零写入、第二文件失败回滚、路径校验。
- WeChat：两个开关独立编号、账号隔离、共享实验原条目保留、原始状态恢复、第二文件部分写入失败后双文件回滚、损坏缓存与非法路径拒绝。
- X：系统 NSKeyedUnarchiver 交叉解码、四个覆盖键与其他项保留、按账号恢复、当前账号启动缓存及本地高亮设置、旧备份补全、双文件部分写入失败回滚、非法类型／路径和损坏格式拒绝、其他 App 版本结构兼容时可开启。
- 京东：数字与字符串类型准确、主题及启动字段联动、保留其他配置、恢复原始缺省节点、第二及第三文件失败回滚、其他 App 版本结构兼容时可开启、符号链接与损坏格式拒绝、开启后灰度文件不可覆盖或删除、关闭后解除锁定。
- 微博：三个实验字符串、已有 Alchemy 条目同步、其他字段保留、恢复时删除新增键、第二文件失败回滚、实验文件锁定与解锁、符号链接和路径跳转拒绝。
- 淘宝：六个字符串与启动缓存联动、其他字段和内容摘要保留、恢复时删除新增键、第二文件失败回滚、并发写入停止、其他 App 版本结构兼容时可开启、符号链接和路径跳转拒绝。
- hotd0g：FileProvider 标识拆分、书签 TOC/记录重建与重复序列化一致性、损坏书签拒绝、可达路径判定与子项完整路径。

QQ 1.0.0 已由用户实机验证；X 与京东文件方案已按上述步骤在 SE2 验收。新版工具页面及京东跨沙盒操作仍需侧载整包确认，文件方案验证不等于整包所有交互均已实机验证。

## 签名与上游

IPA 为带原上游权限的 ad-hoc 包，需由侧载工具重签。使用 worse_query 时需保留 `com.apple.security.application-groups`，模板值仍是 `group.com.example.wcduoglass`；签名工具可以调整实际组名，hotd0g 不依赖该权限。覆盖升级时请保留相同签名身份与应用标识。

`worse_query.m` 和 `worse_query.h` 原样复制，未分析或修改。`WQHotdog.h` 取自 WQ Files 当前上游且未改动；`WQHotdog.m` 保留书签改写、XPC 与授权主逻辑，仅把日志接入本工具的内存日志、将用户提示改成中文与“玻璃助手”，并移除 WQ Files 专属的 Signulous 文案分支。`UpstreamManifest.json` 记录各上游文件的来源和哈希。

本工具在修改前保存备份并回读校验，不能保证被系统强制终止或断电时自动恢复未完成事务。操作时应先完全退出目标 App，避免其并发写入。

## 许可

本项目基于 WCDuoGlass，许可证见 `LICENSE`。底栏动画来自同版 QQ 原装资源，权利属于原权利人，仅供本地缓存补齐。

## 1.2.1 修复

- 修复 X 容器已找到却被路径校验拒绝的问题：合法 `/private/var` 与 `/var` 别名均接受，仍按固定容器前缀与 UUID 校验。
- 两种路径写法共用 X 原始设置记录，并兼容 1.2.0 的备份。
- X 首页入口和详情页改用黑底白色 X 矢量标识。
- 增加真实目录别名下的账号识别与备份恢复回归测试，非法路径仍拒绝。

## 1.5.4 更新

- 解除 X、京东、淘宝的 App 版本白名单与界面禁用条件，文件结构、路径、备份和回滚检查继续保留。
- 京东启动版本阈值从用户数据目录读取并自动写入，新增有效备用字段、空白清理和缺失处理测试。
- 不修改其他应用自身的系统或设备门槛，解除工具版本限制不等于验证全部 App 版本的视觉效果。

## 1.5.5 更新

- 新增首次使用弹窗，原文提示“严禁倒卖，谁倒卖死全家”。
- “确定”按钮倒计时十秒后启用，确认前阻止首页点击与辅助功能访问。
- 确认后持久保存状态，后续启动与覆盖升级不再重复提示。

## 1.5.6 更新

- X 的液态玻璃开关使用蓝色开启轨道，修复深色模式中白色轨道与白色滑块难以区分的问题。

## 1.5.8 更新

- 新增 hotd0g 跨应用访问通道，移植自 WQ Files `WQHotdog`；worse_query 仍原样保留。
- 自动模式先走 worse_query，授权失败、缺少 App Group 或系统已修补 worse_query 时自动回退 hotd0g。可在任一应用的“连接与签名设置”里改为“优先 hotd0g”或“仅 worse_query”。
- 新增 hotd0g 本地载体选择与连通测试，支持选择“我的 iPhone”中的文件夹保存 FileProvider 书签；iCloud 云盘开启时自动寻找可用书签。新增访问状态、诊断日志与一键复制。
- Info.plist 改为显式生成，明确启用文件共享与原地打开文档，使本工具自己的 Documents 可作为 hotd0g 的自动本地载体来源。
- 容器发现新增 LSApplicationWorkspace 兜底并统一 `/var`、`/private/var` 容器路径；所有授权失败提示会带上实际通道与原因。
- 新增 hotd0g 书签序列化、路径判定与完整子路径回归测试；worse_query.h/.m 哈希未变。

## B 站国内版与国际版

首页的两个入口分别管理国内版 `tv.danmaku.bilianime` 和国际版 `com.bilibili.inter`。参照 QQ 的适配流程，共用容器自动发现、worse_query / hotd0g 授权与 GlassWorker 串行执行，直接读写 `Library/Preferences/dd_core_data.plist`。进入页面、刷新和自动检测只读取配置；只有用户切换开关或点击恢复时才写入。无需手动选择配置文件。自动定位失败时可在“连接与签名设置”指定对应容器。

每次开启前通过系统函数 `sysctlbyname("hw.machine")` 获取运行玻璃助手的当前 iPhone 硬件标识（例如 `iPhone19,7`），不使用 uname、固定默认机型或机型对照表。获取失败或格式不合法时停止写入。将 `dd.adaptive_layout.enabled` 写为字符串 `"true"`，仅把本机标识追加到 `adaptive_layout.ios_models` 的字符串 JSON 数组，保留已有机型。关闭只把主开关设为字符串 `"false"`，并在首次备份可用时解除本工具固定的版本号。

首次原始设置与每次操作的完整文件备份位于本工具 `Documents/Backups/Bili/<Bundle ID>/<容器 UUID>/`。先保存并回读备份，写入前重新比较源文件，写后逐字节回读和结构校验，写入或回读失败时回滚。符号链接、路径跳转、可读容器元数据与应用标识不符、重复灰度条目或损坏配置均停止写入。恢复只还原两项实验及仍由本工具固定的版本号，保留其他配置、条目元数据与服务端更新的版本。

开启会固定两层配置版本为 999999，可能影响后续灰度更新。自适应底栏的实际外观还取决于系统版本和安装包的兼容设置。配置格式参考 [GlassForSlabs](https://github.com/VincentGan260/GlassForSlabs/blob/ce11e14/Sources/ObjC/ZBBiliStore.m)。

配置与文件事务测试已接入 `./test.sh`，覆盖当前机型追加、未来机型、重复开启、开关恢复、国内／国际版备份隔离、备份失败停止、并发修改、部分写入及回读失败回滚。离线测试与 Release 构建通过不等于跨沙盒写入和玻璃外观已在真机验收；国内版 9.24.0 的既有研究确认了这两个配置入口，国际版目前沿用相同文件结构，需要分别实机确认。

## 1.5.10 修复

- 修复 B 站在读取系统容器元数据时因权限不足而中断的问题。元数据仅在可读时辅助核对归属，系统拒绝读取时继续检查业务配置；仍保留目标文件的路径、格式和回读验证。
- 所有目标读取均使用只读文件描述符，避免系统文件的读取失败显示为“没有保存文件权限”。不修改系统元数据的内容或权限。
- 移除 B 站导入／导出文件入口。进入页面自动读取状态，用户点击开关或恢复按钮后才写入。
- 新增权限拒绝场景及检测零写入回归测试；QQ 与原有授权实现保持原样。

## 1.5.11 修复

- 修复写入后刷新误定位到玻璃助手自身备份目录的问题。inode 扫描只接受目标容器根下的 `Library/Preferences/<Bundle ID>.plist`，不再把路径中含 Bundle ID 当成命中；所有发现入口排除助手自身容器与容器子目录。
- B 站刷新优先复查本次运行已经验证过的目录；原目录失效时重新发现并验证。读写层再次拒绝助手自身目录。
- 保留 App Groups、既有授权实现、首次备份和手动开关行为；新增备份污染、反复刷新与原目录失效回退的回归测试。


## 1.6.0 · TikTok 与界面更新

- 新增 TikTok 48.2.0 底栏模块，依据用户提供的 SE2 iOS 26.0.1 冷启动成功案例。进入页面和刷新只读取状态，用户切换开关后才写入。
- 主文件 `Library/AWEStorage/UnifyStorage.sqlite`，只更新 UNIFYTABLE 中 DOMAIN=`com.aweme.AWEStorage.foundation`、KEY=`com.aweme.TTKLibraCommonManager.groupData` 的唯一记录。保留 TYPE、其他行和 WAL／SHM，使用 SQLite 事务与官方备份 API。
- DATA 按 ttzip 01 + Zstandard + NSKeyedArchiver 原结构重编码，只替换 `ttk_tabbar_liquid_glass_config` 中 `ttk_tabbar_liquid_glass_enabled`、`ttk_tabbar_non_fullscreen_liquid_glass_enabled` 的布尔引用，保留共享对象及其他实验。
- 同步 `Documents/infra-filestorage/ab_chunk/regular/com.aweme.TTKLibraCommonManager.groupData.chunk` 和 `__metadata`。校验 FvS1 头、JSON 字节长度及 sizes，写后回读；任一辅助文件或数据库提交失败则回滚。
- 备份在本工具 `Documents/Backups/TikTok/<容器 UUID>/`，含首次字段基线、每次完整 SQLite 快照及记录和辅助文件。恢复只还原两个目标键，保留之后的其他实验变化，不锁配置版本。
- B 站国内／国际版和 TikTok 页面统一为 QQ 同款原生图标、标题、胶囊底栏示意、状态卡片与开关。国内版五项底栏、国际版四项底栏分别显示，国际版布局来自 SE2 临时 Frida 玻璃截图。
- Zstandard 使用 facebook/zstd 1.5.7 的单文件静态库，BSD 许可附于 Resources/Zstd-LICENSE.txt；不依赖手机预装压缩工具或动态注入。

验证使用合成文件和原设备配置的离线副本，真实配置不进入 IPA 或源码包。编码器已对 SE2 原始 ttzip 配置验证：两项开关写为布尔值，其他解码字段不变，可恢复原值。文件事务测试覆盖 WAL 数据、开关恢复、缓存元数据、部分写入失败、提交失败、并发修改和非法路径。新版助手自身在目标设备上的跨沙盒写入仍需整包验收，不能把既有 SE2 研究案例描述为本版工具已验收。

页面预览在独立模拟器宿主中使用生产 View 和模拟状态渲染，不访问任何目标 App 文件。预览状态不进入正式包。


## 1.6.1 · TikTok 配置封装兼容

发现的问题与设备名无关：SE2 实测记录是 ttzip 01 + Zstandard，18PM 导出的记录是直接的 bplist00。两者内部都是 NSKeyedArchiver，旧版只接受前一种。

读取现在按实际文件头识别已确认的两种封装；开启、关闭与恢复保留当前配置的封装，不按机型、账号或客户端版本写死分支。即使首次备份与当前配置的封装不同，也只还原目标字段。未记录解压尺寸的 Zstandard 帧采用有上限的流式解压，避免小内存设备上预分配整块 128 MB。

格式不支持、数据损坏、记录不唯一、字段类型错误或系统 UID 接口缺失时均停止写入，并分别报错。日志仅含编码类型、长度和八字节格式标记，不含配置正文。

测试覆盖压缩／未压缩的开启、关闭、恢复、跨封装恢复、共享布尔／字典引用、其他实验保留、损坏与未知格式拒绝；文件事务测试在两种格式下分别执行。两份真实设备记录都验证了除目标字段外解码值不变；18PM 完整数据库与 WAL 的离线副本另做事务测试，以全部其他行及 TYPE 字段的指纹核对不受修改。真实配置不会收入源码或 IPA。

这套兼容判断用于本工具支持的 iOS 26+ 设备，不代表已经逐台实测全部机型与 TikTok 版本。目标 App 的视觉效果与未知未来格式仍需分别确认。

## 1.6.2 · TikTok 启动快照同步

18PM 在开启后和启动后导出的目标记录、chunk 与元数据完全相同，两个布尔值都为 true，但客户端没有采用。SE2 同版 48.2.0（482034）也复现：Libra groupData 已开启，AWEABTestManager 的活动实验仍返回旧的 false。只补写 `com.aweme.abtestManager.persistDataKey` 中相同的两个字段并冷启动后，活动实验与底栏原生允许条件均返回 true，撤掉观察钩子后显示悬浮底栏。未修改 settings 记录或其他实验。

正式写入现在在同一个 SQLite 事务内同步 groupData 与 persistDataKey 两条记录，仍只修改两项玻璃开关，逐条保留原有封装与 TYPE。辅助 chunk 和元数据同时更新；第二条数据库记录、辅助文件或提交失败时共同回滚。缺少启动快照、未知封装或并发变化时停止，不再仅凭 groupData 报告已开启。进入页面和刷新继续只读。

首次基线和每次操作备份增加启动快照。1.6.0／1.6.1 的原始基线继续保留；首次手动操作时补存旧版从未修改过的启动快照，然后共同支持开启、关闭与按字段恢复。四种压缩／未压缩组合均测试，覆盖旧版假就绪复现、旧备份补全、第二记录失败、提交失败、并发修改、未知及缺失启动快照拒绝。真实设备副本只在隔离临时目录中测试，不进入外发包。

SE2 的文件方案与原生底栏已验证；18PM 安装新版后仍需由用户手动开启并验收效果，不将离线兼容测试表述为全部设备实机通过。

## 1.6.3 · X 滑动高亮适配

开启 X 时一并写入两个新增布尔灰度覆盖和当前登录账号的本地高亮设置，保留原有主开关与第二条件逻辑。已开启旧版玻璃但缺少高亮配置时，页面显示“高亮待补齐”，可手动点击“补齐滑动高亮”，无需先关闭玻璃。刷新只读，不会自动修复或写入。

旧备份首次手动操作时，单独补存新增灰度的当前归档及本地高亮偏好，不覆盖原来两项灰度的首次基线。非当前账号可以预设高亮灰度，但不会提前捕获或修改当前账号的全局偏好；实际切换后再操作时才记录本地基线。关闭和恢复分别还原存在、缺失及 true／false 三种原始本地状态，保留其他灰度的新值与用户已有 `.se2highlightbak` 文件。偏好类型异常、备份损坏或第二文件失败时停止或回滚。

## 1.6.4 · TikTok 空占位记录兼容

用户在 TikTok 自身仍正常时导出的数据库完整性正常，`groupData` 行仍存在，但已是 `TYPE=0、DATA=NULL`；`persistDataKey` 启动快照中的两个玻璃开关均为 true。这种存储状态下，旧版助手把空占位当成找不到配置，导致页面读取报错。

现在只将已确认的 `TYPE=0、DATA=NULL` 组合识别为空占位，以启动快照和合法 chunk、元数据共同判断状态。Libra 归档仍为 BLOB 时继续校验并同步它；为空占位时，开启、关闭和恢复均保持该行及 TYPE 原样，不拿历史备份重新填入。启动快照仍必须存在并且可解析，未知类型、损坏数据、重复或缺失记录继续拒绝。

备份可以记录空占位，兼容原来包含完整 Libra 归档的备份。若 TikTok 后来重新生成该归档，在首次手动操作时补存它的基线，不覆盖启动快照和 chunk 的原始状态；恢复仍只处理管理的字段。检测及刷新不创建、补全备份，也不写配置。SQLite 执行失败、记录缺失、DATA 类型异常与重复记录分别报告，不再统一显示找不到记录。

测试覆盖压缩／未压缩启动快照、空占位检测与开关恢复、历史完整归档备份、空占位后重新生成归档、并发重建、辅助文件和数据库失败回滚，以及未知 NULL 组合、缺失启动快照和损坏缓存拒绝。另用用户最新数据库与 WAL 的隔离副本验证，原始导出保持不变。X 高亮适配代码保持 1.6.3 原样。

## 1.6.5 · TikTok 清空缓存登记与状态显示

用户最新的主数据库仍为 Libra 空占位，启动快照两个开关均为 true。实际 chunk 也完整且开关为 true，但元数据已把该 chunk 的 sizes 置为 0，旧文件仍留在磁盘。旧版把零登记当成文件长度损坏，还将辅助缓存检查混入总开关判断，导致助手显示未开启并拒绝操作。

现在启动快照单独决定玻璃开关显示；辅助缓存状态独立报告。仅在 Libra 是 `TYPE=0、DATA=NULL`、目标 size 为数字 0、status 为数字 0 且 keys 为空数组这一已确认的联合状态下，将缓存登记视为已清空。开启、关闭和恢复只管理实际生效的数据库记录，保留 chunk 与元数据逐字节不变，不重建已清空索引。登记长度正常时继续同步缓存；正值长度不一致、未知零值组合、损坏结构与非法类型仍拒绝写入。

首次在清空登记状态操作时，备份标记辅助文件尚未管理；将来 TikTok 重新登记有效缓存后，首次手动同步才捕获它的原始基线，保留已有启动快照基线。相反，历史正常缓存的备份也不能写回当前已清空的索引。进入页面和刷新继续只读；有效缓存与启动开关不一致时可手动点击“同步底栏配置”。

回归矩阵包含完整归档／空占位、压缩／未压缩启动快照、有效／清空的缓存登记、重新登记与并发变化、旧备份、关闭恢复及失败回滚。用户最新数据库与当前真实缓存成对验证，另保留之前的真实样本验证；不将文件副本测试等同于全部设备及未来版本实测。

本地化资源位于 `Resources/Localization`。运行 `bash test-localization.sh` 可在主机验证五语资源、系统语言匹配、语言选择保存和动态参数格式，无需模拟器或手机。

构建 31 修复切换语言后首页功能标签、样式选项及账号列表未及时更新的问题。`bash test-localization-rendering.sh` 会在 macOS 主机的同一个 SwiftUI 视图内连续切换五种语言，并验证标签实际渲染结果，不使用模拟器。

2.0.0 对外版本使用构建号 32，包含五语支持及语言切换刷新修复。首页和关于页的版本文字统一读取应用版本。
