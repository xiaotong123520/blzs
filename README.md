# Glass Assistant

English | [简体中文](README.zh-CN.md)

Glass Assistant 2.3.0 (build 38) by Tong is an iOS utility for managing Liquid Glass interface settings in supported third-party apps. It is based on [WCDuoGlass](https://github.com/PIE-xu/WCDuoGlass).

Supported apps include QQ, Bilibili (mainland China and international editions), TikTok, Instagram, Facebook, WeChat, X, JD.com, Weibo, Taobao, Xiaohongshu (RED), WeCom, Dianping, and YouTube. An experimental-key probe mode covers apps with no publicly known keys (see “What's new in this release” below). Each app module manages its own settings, backups, and restoration. Feature availability and appearance depend on the iOS version, device, and target app.

The interface supports Simplified Chinese, Traditional Chinese, English, Japanese, and Korean. It follows your system language preferences by default and falls back to English when none of the supported languages match. Use the settings button in the upper-right corner of the home screen to select a language manually. Changes take effect immediately and are saved for future launches. Version 2.1.0 includes TikTok configuration and cache compatibility fixes, diagnostic exports, the Messenger module, and seven Liquid Glass flags with the official highlight setting for X.

## What's new in this release (2.3.0)

- **Deep probe, written in-house following the upstream mechanisms** (AB-experiment caches / plist / MMKV / SQLite / JSON config writes, backup-and-restore, container discovery): the probe now also drills into stringified JSON values (the Taobao `content` / Bilibili `prod_data` shape) and can flip a boolean found inside, scans `Library/Application Support`, and performs a read-only raw-byte keyword scan of MMKV/SQLite files (hits are display-only; raw bytes are never written, to avoid breaking CRC/indexes).
- **Probe catalog expanded from 39 to 130 probe-only apps (146 apps in total in the experiment list, including the 16 verified modules)** (Bundle IDs verified via the iTunes Search API on 2026-12-24): Telegram, WhatsApp, Signal, Discord, Reddit, Snapchat, Threads, LinkedIn, Pinterest, Twitch, Spotify, Netflix, ChatGPT, Claude, Gemini, DeepSeek, Notion, Slack, Teams, Outlook, Gmail, Google Maps, Chrome, Firefox, Edge, 1Password, GitHub, Zoom, Airbnb, Uber, Booking.com, Amazon CN, eBay, Duolingo, Kindle, Hema, Dingdong, Pupu, Yonghui, RT-Mart Fresh, Sam's Club, IKEA, Decathlon, Uniqlo, Zhuanzhuan, Autohome, Dongchedi, Hello, Caocao, Mafengwo, Tuniu, Tongcheng, Huazhu, Atour, Zhixing, Umetrip, VeryZhun, Tmall, Luckin, Heytea, Mixue, KFC, McDonald's, Lianjia, Beike, 58.com, Zhaopin, Liepin, Keep, Codoon, Boohee, DXY, Haodf, Ping An Good Doctor, JD Health, Zuoyebang, Youdao, Baicizhan, Dedao, Ximalaya, Fanqie, Qimao, Qidian, QQ Reader, iReader, Tencent Comics, Huya, Douyu, Momo, Tantan, and Soul. These have **no publicly verified keys** — a four-way GitHub sweep on 2026-12-24 found none — so they are probe-only: a hit is flipped with backup and read-back verification, no hit means nothing is written. Banking/government/operator apps are deliberately excluded (config tampering risks account controls); CMB and 12123 already ship official Liquid Glass.
- Author: Tong. Open source under GPL-3.0-or-later, unchanged; upstream credits retained.

## What's new in 2.2.0

- **New verified modules**: Xiaohongshu (RED), WeCom, Dianping, and YouTube. Their experimental keys, configuration paths, and write methods are ported from the public implementation in [VincentGan260/GlassForSlabs](https://github.com/VincentGan260/GlassForSlabs) (GPL-3.0-or-later); see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Xiaohongshu's Liquid Glass path requires iOS 27.1 or later.
- **Experimental-key probe mode**: for apps with no publicly known experimental key, the assistant only performs a read-only scan of their configuration (preference plists, JSON, MMKV, SQLite, and similar) for keywords such as `liquid`, `glass`, `solarium`, `foldable`, `tabbar`, `redesign`, and `ios26`/`ios27`. Only when a real switch is found does it record the original value, take a full backup, flip that single key, and verify by reading it back; if nothing is found it simply reports that, and never writes a guessed key. Coverage overview (about 39 apps): Douyin, Toutiao, and Feishu (ByteDance); Weibo International (Lite); Xianyu, Fliggy, Quark, UC Browser, Amap, Ele.me, and DingTalk (Alibaba); QQ Music, Tencent Video, WeRead, QQ Browser, and Tencent Meeting (Tencent); Bilibili Comics; plus Pinduoduo, Kuaishou, Zhihu, NetEase Cloud Music, Kugou Music, Meituan, Baidu Maps, Didi, Douban, Hupu, Dewu, Vipshop, Suning, Ctrip, Qunar, BOSS Zhipin, Maimai, WPS, the Baidu app, iQIYI, Youku, and Mango TV. Alipay and Sogou Input already ship official Liquid Glass support, and iFlytek Input and 12306 are out of scope for probing.
- **Verification and availability**: the new modules and the probe mode have **not yet been verified on a real device**; results depend on the iOS version, device, and target app version. This repository has **not published an IPA** and offers no GitHub Releases download. To get an IPA, push the source to your own GitHub repository and let GitHub Actions build it (`.github/workflows/build.yml`, on push to `main` or manual `workflow_dispatch`), then download the unsigned IPA or the ad-hoc-signed IPA (with `QQGlassHelper.entitlements` embedded) from that run's Artifacts and re-sign it with your own signing identity or sideloading tool. You can also build locally with `./build.sh`.

Every app module has an **Export diagnostics** button. You can also open **Settings → Export diagnostics** from the home screen without running app detection. Generate a ZIP containing device information, the assistant version, optional target app version information, and redacted logs. Detection failures do not prevent report export.

Configuration samples are optional and disabled by default. When enabled, the default **Read target app directly** source reuses the assistant's existing cross-app access path to locate the target container and read only allowlisted configuration files, without requiring WQ Files or an exported copy first. You can instead choose an **Exported configuration copy** through the system file picker, for example a folder exported with WQ Files. The assistant never launches WQ Files. For Instagram copies, select an account `.data` folder, the `mobileconfig` folder, or an exported shared-container root; other modules accept an exported root containing `Documents` and `Library`. Unknown Instagram parameter mappings can be packaged without passing the existing configuration parser. If the target app or access path is unavailable, the base report and collection notice are still produced. See [docs/DIAGNOSTICS.md](docs/DIAGNOSTICS.md) for the file allowlists and collection limits.

Review diagnostic archives before sharing them privately. Log redaction is best-effort, and raw configuration samples may still contain account information. Nothing is uploaded automatically, and source files are opened read-only; live access tokens are released when collection finishes.

The current app requires **iOS 26.0 or later**. Before making changes, fully close the target app from the app switcher. Open Glass Assistant, select the relevant app module and account or configuration, apply your settings, then reopen the target app. On first launch, wait for the usage notice countdown to finish before confirming it.

To build the project, you need macOS, a full Xcode installation with the iOS 26 SDK or later, and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
git clone https://github.com/ssdsl0126/GlassAssistant.git
cd GlassAssistant
xcodegen generate
open QQGlassHelper.xcodeproj
```

Configure your own signing team and bundle identifier in Xcode. This repository contains no signing certificates, private keys, or provisioning profiles. Cross-app access uses worse_query and hotd0g, whose availability depends on the system version, signing configuration, and device state. The worse_query route requires the App Groups entitlement. Its template is provided in `QQGlassHelper.entitlements`. When upgrading an existing installation, keep the same signing identity and bundle identifier to retain access to its data and backups.

Run the following command to generate a local IPA for re-signing with a sideloading tool. The default output is `dist/GlassAssistant-2.3.0.ipa`.

```sh
./build.sh
```

Set `QQGLASS_BUILD_ROOT` to override the build directory, or `QQGLASS_IPA_OUTPUT` to override the output IPA path. Building locally does not upload anything to GitHub. This repository has not published an IPA or GitHub Releases; push the source to your own repository to build with GitHub Actions and download the unsigned and ad-hoc-signed IPAs from the run's Artifacts (see “What's new in this release” above).

The local tests use temporary fixtures and stand-ins for the authorization interfaces. The language rendering test uses a native macOS SwiftUI host view to switch through all five languages. It does not start an iOS simulator or operate a phone.

```sh
./test.sh
./test-localization.sh
./test-localization-rendering.sh
./test-diagnostics.sh
```

| Path | Contents |
| --- | --- |
| `Sources/` | SwiftUI views, state models, configuration handling, and access adapters |
| `Sources/Upstream/` | Upstream code with its original attribution notices |
| `Sources/Vendor/Zstd/` | Zstandard and its BSD license |
| `Resources/Localization/` | Interface strings and app display names for all five languages |
| `Assets.xcassets/`, `Resources/` | Icons, animations, and resource manifests needed to build the app |
| `Tests/` | Configuration transactions, restoration, format compatibility, and language switching tests |
| `project.yml` | XcodeGen project definition |
| [docs/IMPLEMENTATION.md](docs/IMPLEMENTATION.md) | Implementation details and historical verification notes, in Simplified Chinese |
| `UpstreamManifest.json` | Upstream sources, versions, and file hashes |

The complete project is distributed under **GPL-3.0-or-later**. See [LICENSE](LICENSE) for the full license text and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for upstream and third-party attribution. The attribution document is currently in Simplified Chinese. Third-party icons, animations, and trademarks remain the property of their respective rights holders and are not relicensed under the project's code license.
