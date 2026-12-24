# 第三方声明

完整工程沿用 GPL-3.0-or-later。第三方文件的原始版权及许可证声明保留在对应文件、随附许可文本和资源说明中。



| 来源 | 本工程中的用途 | 原有许可或权利说明 |
| --- | --- | --- |
| [WCDuoGlass](https://github.com/PIE-xu/WCDuoGlass) | 上游项目及 `Sources/Upstream/` 中的访问、缓存处理代码 | GPL-3.0-or-later，全文见 `LICENSE` |
| [WQ Files](https://github.com/kolbicz/WQFiles) | hotd0g 适配所依据的 `WQHotdog` 实现 | GPL-3.0-or-later，保留文件内作者和来源声明 |
| [hotd0g](https://github.com/lostfnm/hotd0g) | Simon Münch（lostfnm）的上游实现 | GPL-3.0-or-later |
| [WBDuoGlass](https://github.com/QQ1828848182/WBDuoGlass) | 微博实验键及 AB 文件布局参考，作者 QQ1828848182 | GPL-3.0，来源提交见 `UpstreamManifest.json` |
| [GlassForSlabs](https://github.com/VincentGan260/GlassForSlabs)（作者 VincentGan260） | B 站配置格式与部分资源来源参考；2.2.0 新增的小红书、企业微信、大众点评、YouTube 模块的移植来源（实验键名、配置路径与写入方式据其公开实现移植/复核） | GPL-3.0-or-later，相关来源见 `Resources/OpenSourceNotice.txt` |
| [Zstandard 1.5.7](https://github.com/facebook/zstd/tree/v1.5.7) | `Sources/Vendor/Zstd/` 中的编码库 | 使用 BSD-3-Clause 分支，全文见该目录的 `LICENSE` 及 `Resources/Zstd-LICENSE.txt` |
| 对应应用的图标与 QQ 动画 | 构建所需的展示和缓存恢复资源 | 相关权利归各自权利人，见资源清单及 `Resources/OpenSourceNotice.txt`，不以 GPL 重新授权 |

`UpstreamManifest.json` 记录已知上游版本、原始文件摘要和本工程文件摘要。修改后的源文件继续保留上游声明，完整源码及构建脚本一并提供。

- zhosix/LiquidGlassHelper（https://github.com/zhosix/LiquidGlassHelper，GPL-3.0）：微博反向键 `feature_use_liquidGlass_tab_disable` 的来源参考。

## Facet / Samae (Solarium keys reference)
- huami1314/Facet and Mikasa-san/Samae, both GPL-3.0. The three system Solarium
  preference keys were cross-checked against both projects (see search-github.md);
  the module in Sources/SolariumModule.swift is an original implementation by Tong.
玻璃助手 © 2026 Tong · 微信 CintaLt，GPL-3.0-or-later
