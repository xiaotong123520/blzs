#!/bin/bash
set -euo pipefail
project_root="$(cd "$(dirname "$0")" && pwd)"
build_root="${QQGLASS_BUILD_ROOT:-$project_root/.build}/localization-tests"
mkdir -p "$build_root"
cd "$project_root"
for language in zh-Hans zh-Hant en ja ko; do
    ditto "Resources/Localization/$language.lproj" "$build_root/$language.lproj"
    plutil -lint "Resources/Localization/$language.lproj/Localizable.strings" "Resources/Localization/$language.lproj/InfoPlist.strings"
done
xcrun swiftc Sources/Localization.swift Sources/AppLanguageSettings.swift Tests/LocalizationTests.swift -o "$build_root/localization-tests"
"$build_root/localization-tests"
