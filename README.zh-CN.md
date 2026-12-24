# 玻璃助手

[English](README.md) | 简体中文

Glass Assistant 2.3.0（构建 38），作者 Tong，是用于管理第三方应用液态玻璃界面配置的 iOS 工具，基于 [WCDuoGlass](https://github.com/PIE-xu/WCDuoGlass) 开发。

支持 QQ、哔哩哔哩国内版与国际版、TikTok、Instagram、Facebook、WeChat、X、京东、微博、淘宝、小红书、企业微信、大众点评和 YouTube，并为无公开实验键的 App 提供实验键探测模式（见下「本版新增」）。各模块独立管理配置、备份与恢复。具体可用效果取决于 iOS、设备和目标应用的实现。

界面提供简体中文、繁体中文、英语、日语和韩语，默认跟随系统，不匹配时使用英语。首页右上角的设置按钮可以手动切换语言，选择会立即生效并保存。2.1.0 包含 TikTok 配置与缓存兼容修复、完整诊断导出、Messenger 模块，以及 X 的七项液态玻璃灰度和官方高光入口。

## 本版新增（2.2.0）

- **新增已验证模块**：小红书、企业微信、大众点评、YouTube。实验键名、配置路径与写入方式移植自 [VincentGan260/GlassForSlabs](https://github.com/VincentGan260/GlassForSlabs) 的公开实现（GPL-3.0-or-later），声明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。其中小红书的玻璃路径依赖 iOS 27.1 或更新系统。
- **实验键探测模式**：对无公开实验键的 App 只做只读扫描，在其配置（偏好 plist、JSON、MMKV、SQLite 等）中查找 `liquid`、`glass`、`solarium`、`foldable`、`tabbar`、`redesign`、`ios26`/`ios27` 等关键词；命中真实开关后才记录原值、完整备份、单键翻转并回读校验，未命中只报告“未发现”，不写入任何猜测键。覆盖概述（约 39 个）：字节系的抖音、今日头条、飞书；微博国际版（轻享版）；阿里系的闲鱼、飞猪、夸克、UC 浏览器、高德地图、饿了么、钉钉；腾讯系的 QQ 音乐、腾讯视频、微信读书、QQ 浏览器、腾讯会议；哔哩哔哩漫画；以及拼多多、快手、知乎、网易云音乐、酷狗音乐、美团、百度地图、滴滴、豆瓣、虎扑、得物、唯品会、苏宁易购、携程、去哪儿、BOSS 直聘、脉脉、WPS、百度 App、爱奇艺、优酷、芒果 TV。支付宝、搜狗输入法已由官方适配液态玻璃，讯飞输入法与 12306 不在探测范围内。
- **验证与获取状态**：本版新增模块与探测模式**尚未真机验证**，实际效果取决于 iOS、设备和目标 App 版本。本仓库**未发布 IPA**，也没有 GitHub Releases 下载。需要 IPA 时，请将源码推送到自建的 GitHub 仓库，由 GitHub Actions（`.github/workflows/build.yml`，推送到 `main` 或手动触发 `workflow_dispatch`）构建，在该次运行的 Artifacts 中下载未签名 IPA 或 ad-hoc 签名（嵌入 `QQGlassHelper.entitlements`）IPA，再用自己的签名身份或侧载工具重签安装；也可以在本地运行 `./build.sh`。

每个 App 页面右上角都有“导出诊断文件”按钮。也可以从首页“设置 → 导出诊断文件”选择 App，无需先运行检测。诊断 ZIP 包含设备信息、助手版本、选填的目标 App 版本和脱敏日志，检测失败仍可导出。

配置样本默认关闭。开启后默认选择“直接读取目标 App”：复用助手现有的跨应用访问方式定位目标容器，只读白名单配置文件，无需先用 WQ Files 导出副本。也可以改选“已导出的配置副本”，通过系统文件选择器选择例如 WQ Files 等工具导出的文件夹；助手不会启动 WQ Files。Instagram 副本可选择账号 `.data` 文件夹、`mobileconfig` 文件夹或导出的共享容器根目录，其他模块选择包含 `Documents`、`Library` 的导出根目录。未知 Instagram 映射不需要通过现有配置解析器也能打包。目标 App 未安装或访问失败时仍会生成基础报告和收集提示。文件范围及限制见 [docs/DIAGNOSTICS.md](docs/DIAGNOSTICS.md)。

日志脱敏属于尽力处理，原始配置样本仍可能含有账号信息。分享前请检查内容，并私下发送给维护者。导出只读来源配置，不修改配置或自动上传；直接读取使用的访问令牌在收集结束后立即释放。

当前工程最低支持 iOS 26.0。安装后先从后台完全退出目标应用，再打开助手选择对应模块、账号或配置，完成设置后重新打开目标应用。首次使用需等待使用提示倒计时结束并确认。

开发需要 macOS、完整 Xcode、iOS 26 或更新 SDK，以及 [XcodeGen](https://github.com/yonaskolb/XcodeGen)。

```sh
git clone https://github.com/ssdsl0126/GlassAssistant.git
cd GlassAssistant
xcodegen generate
open QQGlassHelper.xcodeproj
```

在 Xcode 中为自己的设备配置签名团队和应用标识。仓库不包含证书、私钥或描述文件。跨应用访问使用 worse_query 与 hotd0g，实际可用性取决于系统版本、签名和设备状态。使用 worse_query 时需保留 App Groups 权限，相关模板见 `QQGlassHelper.entitlements`。覆盖升级时沿用原签名身份和应用标识，以便迁移原有数据与备份。

运行以下命令可在本地生成供侧载工具重签的 IPA。输出默认位于 `dist/GlassAssistant-2.3.0.ipa`，不会上传到 GitHub。

```sh
./build.sh
```

`QQGLASS_BUILD_ROOT` 可指定构建目录，`QQGLASS_IPA_OUTPUT` 可指定 IPA 输出路径。本仓库未发布 IPA 或 GitHub Releases；将源码推送到自建仓库后，可由 GitHub Actions 构建并在 Artifacts 中下载未签名与 ad-hoc 签名两个 IPA（见上「本版新增」）。

本地测试使用临时配置和授权接口替身。语言渲染测试使用 macOS 原生 SwiftUI 主机视图，连续切换五种语言，不启动 iOS 模拟器，也不操作手机。

```sh
./test.sh
./test-localization.sh
./test-localization-rendering.sh
./test-diagnostics.sh
```

| 路径 | 内容 |
| --- | --- |
| `Sources/` | SwiftUI 界面、状态模型、配置读写与访问适配 |
| `Sources/Upstream/` | 保留来源声明的上游代码 |
| `Sources/Vendor/Zstd/` | Zstandard 及其 BSD 许可证 |
| `Resources/Localization/` | 五种语言的界面与显示名称资源 |
| `Assets.xcassets/`、`Resources/` | 构建所需的图标、动画与资源清单 |
| `Tests/` | 配置事务、恢复、格式兼容及语言切换测试 |
| `project.yml` | XcodeGen 工程定义 |
| `docs/IMPLEMENTATION.md` | 模块实现及历史验证记录 |
| `UpstreamManifest.json` | 上游来源、版本和文件摘要 |

完整工程沿用 **GPL-3.0-or-later**，许可证全文见 [LICENSE](LICENSE)。上游及第三方声明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。第三方图标、动画及商标的相关权利仍归各自权利人，不因仓库的代码许可而重新授权。
