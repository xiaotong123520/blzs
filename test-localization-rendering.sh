#!/bin/bash
set -euo pipefail
project_root="$(cd "$(dirname "$0")" && pwd)"
build_root="${QQGLASS_BUILD_ROOT:-$project_root/.build}/localization-rendering-tests"
mkdir -p "$build_root"
cd "$project_root"
for language in zh-Hans zh-Hant en ja ko; do
    ditto "Resources/Localization/$language.lproj" "$build_root/$language.lproj"
done
# 使用 macOS 原生 SwiftUI 主机视图，不启动模拟器或连接手机。
xcrun swiftc Sources/Localization.swift Sources/AppLanguageSettings.swift \
    Sources/GlassCapabilityBadges.swift Tests/LocalizationRenderingTests.swift \
    -o "$build_root/localization-rendering-tests"
"$build_root/localization-rendering-tests" "$build_root/rendering"
