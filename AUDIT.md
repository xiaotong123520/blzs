# 玻璃助手 2.2.0 审计报告（总监+产品经理汇总）

日期：2026-12-24。方法：20 个子代理分工（3 调研 + 3 构建 + 14 审计/深挖，其中 6 个因推理限流 429 出错，后以 3 个合并任务重跑补齐，共实际完成 17 份子报告）。本地无 macOS/Xcode/Swift 工具链，未编译、未真机验证；所有结论为源码静态审计。

## 基底与出处（GPL-3.0-or-later，保留许可）

- 本体：ssdsl0126/GlassAssistant 2.1.0（build 36，commit 9cb6b6d），即截图「玻璃助手 1.6.9」的公开仓库后续版本。GPL-3.0-or-later。
- 上游：PIE-xu/WCDuoGlass（微信）、QQ1828848182/WBDuoGlass（微博）、kolbicz/WQ Files（hotd0g 接入）、lostfnm/hotd0g、forcequitOS/worse_query。
- 新增移植：VincentGan260/GlassForSlabs（commit 36bb555，GPL-3.0-or-later）小红书/企业微信/大众点评/YouTube。
- 参考合并：zhosix/LiquidGlassHelper 1.0.6（commit d618676，GPL-3.0）微博反向键。
- 机制：worse_query 优先、缺 App Group 自动尝试 hotd0g；iOS 18/27 需 FileProvider 书签；各 App 独立开关与备份。

## 支持 App 全表（17 个入口）

### 基底已有（12 入口 / 11 App，B站双版）
| App | Bundle ID | 键/路径要点 | 出处 |
|---|---|---|---|
| QQ | com.tencent.mqq | qq_liquid_glass_enabled_key_switch + quiswitch_use_liquid_glass_system_style_key_switch（Documents/mmkv/<QQ号>_mmkv.UnitedConfig.storage）+ qq_liquid_glass_enabled_<QQ号>（偏好 plist）；动画资源只补缺失 | audit-qq-bili.md |
| B站国内/国际 | tv.danmaku.bilianime / com.bilibili.inter | Library/Preferences/dd_core_data.plist，dd.adaptive_layout.enabled="true" + adaptive_layout.ios_models 追加本机型号，版本钉 999999 | audit-qq-bili.md |
| 微信 | com.tencent.xin | clicfg_ios26_redesign_enabled，WechatPrivate/<MD5>/mmexpt/{exptappkey,exptappitem}.cache PBCoder 插入 | research-upstream.md |
| 微博 | com.sina.weibo | p_current_liquidGlass_tab_enable 等 3 键 + 本版合并 feature_use_liquidGlass_tab_disable（反向，源 zhosix）；WBAB2*.plist + Alchemy，UF_IMMUTABLE 锁 | audit-wc-wb-jd-tb.md、audit-zhosix.md |
| 京东 | com.360buy.jdmobile | 三文件联动：主题 navType=1/navStyle=0、灰度 GlassEffectAdapter.Switch.enable="1"、偏好 JDTabBar_theme_nextNavType（假液态） | audit-wc-wb-jd-tb.md |
| 淘宝 | com.taobao.taobao4iphone | orange_storage 六键（前三 "false" 后三 "true"），config+launch 双写 | audit-wc-wb-jd-tb.md |
| TikTok | com.zhiliaoapp.musically | ttk_tabbar_liquid_glass_enabled 等 2 键，AWEStorage/UnifyStorage.sqlite + ab_chunk | audit-intl-bytedance.md |
| Instagram | com.burbn.instagram | mc_overrides.json，98398:ig_ios_igds_lucent_m1 参数 tab_bar_style | audit-intl-bytedance.md |
| Facebook | com.facebook.Facebook | mc_overrides.json，80843:fbios_navigation_floating_tab_bar 双参数 | audit-intl-bytedance.md |
| Messenger | com.facebook.Messenger | 102680:mios_liquid_glass 浮动底栏交互（非完整玻璃） | audit-intl-bytedance.md |
| X | com.atebits.Tweetie2 | ios_liquid_glass_redesign_enabled 等 8 键归档 + 偏好门控 | audit-intl-bytedance.md |

### 本版新增已验证（4，移植 GlassForSlabs）
| App | Bundle ID | 键/路径要点 |
|---|---|---|
| 小红书 | com.xingin.discover | ios_liquid_glass_enable + ios_device_foldable_arr/use_once 及 34/57 键 profile，configCenter representation JSON + MMKV v3 双写；iOS 27.1+ |
| 企业微信 | com.tencent.ww | WWKLegacyUIKitAppearanceForceEnabled=-1，Documents/MMappedKV/mmkv.default 追加日志+.crc |
| 大众点评 | com.dianping.dpscope | enable_home_liquid_tabbar，Halo_cip_key_newparam 归档 UID 改写+冻结 |
| YouTube | com.google.ios.youtube | coldConfig 标志 0x2ba0165/0x2ba0166（播放器组件，非底栏） |

### 实验键探测模式（39 App）
抖音、拼多多、快手、知乎、网易云音乐、酷狗音乐、美团、饿了么（淘宝闪购）、高德地图、百度地图、滴滴、闲鱼、豆瓣、虎扑、得物、唯品会、苏宁易购、携程、飞猪、去哪儿、BOSS直聘、脉脉、钉钉、飞书、腾讯会议、WPS、夸克、UC浏览器、百度、QQ音乐、哔哩哔哩漫画、腾讯视频、爱奇艺、优酷、芒果TV、今日头条、微博国际版、微信读书、QQ浏览器。
- 39 个 Bundle ID 已用 Apple iTunes Search/Lookup API 逐个核实（audit-bundleids.md），全部可扫描。
- 逻辑：只读扫 Library/Preferences + Documents 浅层 plist/JSON，键名含 liquid/glass/solarium/foldable/duo/redesign/adaptive_layout/tabbar 等才列出；仅布尔/"true"/"false" 可翻转，写前完整备份、回读校验、失败回滚；自定义键入口同样走备份事务。未命中不写猜测键。
- 深挖结论：字节（抖音/头条/飞书）、阿里（闲鱼/飞猪/饿了么/夸克/UC/高德）、腾讯（QQ音乐/微信读书/QQ浏览器/腾讯会议/腾讯视频）、视频系（漫画/爱奇艺/优酷/芒果TV/知乎/豆瓣/虎扑/网易云/酷狗）均无公开已验证键，不能升级；微信读书/QQ音乐/优酷/高德可能官方已适配，待真机目视。支付宝、搜狗输入法官方已适配不收录；讯飞输入法、12306 不支持。

## 本版集成修复（审计 P1）
- GlassPortCommon 容器路径接受 /private/var/containers/... 形态（原只认 mobile 形态，四新模块会全报路径无效）。
- 四新模块 inspect 失败保留 container，还原按钮不再被禁用。
- 大众点评/YouTube 关闭改为先还原基线、无基线再写 false（对齐上游语义）。
- 探测目录 39 个 Bundle ID 全部补齐核实值；探测入口注册进 AppRegistry。
- 关于页补 GlassForSlabs、LiquidGlassHelper 链接，版本兜底 2.2.0；THIRD_PARTY_NOTICES 增补两家。
- 版本 2.2.0 (37)；新增 .github/workflows/build.yml（macos-26、xcodegen、无签名+ad-hoc 双 IPA artifact）。

## 已知问题/未验证（产品经理清单）
1. 未编译未真机：本地无 Xcode；pbxproj 仍是 2.1.0 清单，构建前必须 xcodegen generate（build.sh/CI 已含）。
2. 新增四模块+探测零自动化测试；227 个新 GL 文案未入 5 语言 strings，非中文回退中文。
3. 微博四字典层（push/rescue/manual）与 validVersion 失效判定未合并（zhosix 有，P0 后续）；TikTok 28 键/第四行/亚洲区 Ame 未合并（需真机分组验证）。
4. QQ 容器路径不规范化、B站无基线关闭不解 999999、淘宝基线先于校验等基底问题（见 audit-qq-bili/audit-wc-wb-jd-tb），本版未动基底逻辑。
5. 企业微信「还原」只追加 =1 不回原始字节（继承上游语义）；大众点评备份无容器身份校验。
6. 探测扫描器盲区：不下钻字符串化 JSON（如 B站 prod_data、淘宝 content）、不读 MMKV/SQLite，字节/腾讯系未命中不等于无键。
7. CI macos-26 runner 可用性未验证；App Groups 占位 ID 需使用者自签时处理。

## 还差什么
- 用户在 GitHub 自建仓库并推送本目录（Phoenix 不代推新仓），Actions 构建出未签名/ad-hoc IPA，或本地 Mac 跑 ./build.sh。
- 真机逐 App 验证：容器授权（尤其 hotd0g 路由子目录）、开关生效、服务端写回、还原。
- 验证通过后再考虑合并微博四字典、TikTok 扩展键。

子报告：research-upstream.md、research-repos.md、research-apps.md、audit-zhosix.md、audit-xhs-dp-yt.md、audit-wecom.md、audit-qq-bili.md、audit-wc-wb-jd-tb.md、audit-intl-bytedance.md、audit-bundleids.md、audit-alibaba.md、audit-tencent.md、audit-video.md、audit-project.md。

## 2.3.0 增补（2026-12-24，四路全网搜 + 自写深度探测）

作者 Tong，开源 GPL-3.0-or-later 不变，上游出处保留。未编译、未真机验证、未推送（推送由另一代理提交到 xiaotong123520/blzs）。

### 搜过但无实证键（0 个新已验证 App）
- 国际社交/AI/办公 46 条（search-intl.md）：可加入 0；官方已适配 23（Telegram/WhatsApp/Signal/Reddit/Threads/Spotify/Netflix/ChatGPT/Claude/Gemini/Slack/Teams/Outlook/Gmail/Chrome/1Password/GitHub/Dropbox/Todoist/Booking/PayPal/Revolut/Apple Music），探测 14，未找到 9。Meta 同栈 mc_overrides 组号未找到，不套用 IG/FB 键。
- 国内电商/生活/出行 68 条（search-life.md）：0 可收录，聚合仓库支持列表与已收录全重合。
- 金融/政务/运营商/健康/教育（search-finance.md）：0 可收录；招商银行/掌上生活/交管12123 官方已适配；金融政务改配置有风控风险，不收录写入开关。
- GitHub 全仓扫荡（search-github.md）：多 App 工具仍只有 GlassAssistant/GlassForSlabs/LiquidGlassHelper 三家，211 个 fork 无一新增 App；weglass 与已收录微信同键；抖音只有自承未验证的猜测键，不采用。

### 自写新增（照上游机制，非现成键）
1. **系统 Solarium 模块**（Sources/SolariumModule.swift，注册 system.solarium）：三键 com.apple.SwiftUI.IgnoreSolariumLinkedOnCheck / IgnoreSolariumOptOut / IgnoreSolariumHardwareCheck=true 写 /var/mobile/Library/Preferences/.GlobalPreferences.plist，出处 huami1314/Facet + Mikasa-san/Samae（GPL-3.0）逐键一致；自写实现，备份原值、关闭还原、回读校验。全局影响、只对系统标准组件有效、重启生效，未真机验证。
2. **深度探测**（ProbeStore）：字符串化 JSON 下钻并可翻转内层布尔（淘宝 content/B站 prod_data 形态）；新增扫 Library/Application Support；MMKV/SQLite 原始字节只读关键词扫描（命中只展示偏移与上下文，永不写字节，防 CRC/索引损坏）。
3. **探测目录 39 → 130 个仅探测 App（实验列表共 146 个，含 16 个已适配）**：新增 91 个（国际 35 + 国内生活 36 + 健康教育阅读直播社交 20），Bundle ID 2026-12-24 经 iTunes Search API（CN/US）逐个核实；全部无公开实证键，命中才写。银行/政务/运营商故意不收录。
4. 修复 ProbeCatalog 重复 case .publicList 编译错误（应为 .commonKnowledgeUnverified）。
5. 版本 2.3.0 (38)：project.yml、关于页兜底、README/README.zh-CN/build.sh 同步；关于页作者 Tong（2.2.0 已改）+ Facet/Samae 出处链接；THIRD_PARTY_NOTICES 增补。

### 未验证
本地无 Xcode，未编译；Solarium 全局写入、深度探测、146 个 App 目录（130 仅探测 + 16 已适配）均待真机逐项验证；新 GL 文案未入多语言 strings，非中文回退中文。
