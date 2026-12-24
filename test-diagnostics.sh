#!/bin/bash
set -euo pipefail
project_root="$(cd "$(dirname "$0")" && pwd)"
build_root="${QQGLASS_BUILD_ROOT:-$project_root/.build}/diagnostic-tests"
mkdir -p "$build_root"
cd "$project_root"
xcrun swiftc Sources/Localization.swift Sources/Diagnostics/*.swift \
    Tests/DiagnosticExportTests.swift -o "$build_root/diagnostic-tests"
fixture_root="$(mktemp -d "$build_root/fixtures.XXXXXX")"
trap 'rm -rf "$fixture_root"' EXIT
"$build_root/diagnostic-tests" "$fixture_root"
