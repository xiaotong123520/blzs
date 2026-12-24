#!/bin/bash
set -euo pipefail
project_root="$(cd "$(dirname "$0")" && pwd)"
build_root="${QQGLASS_BUILD_ROOT:-$project_root/.build}"
output_path="${QQGLASS_IPA_OUTPUT:-$project_root/dist/GlassAssistant-2.3.0.ipa}"
mkdir -p "$build_root" "$(dirname "$output_path")"
cd "$project_root"
xcodegen generate
xcodebuild -project QQGlassHelper.xcodeproj -scheme QQGlassHelper \
  -sdk iphoneos -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath "$build_root/DerivedData" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
stage="$build_root/package"
mkdir -p "$stage/Payload"
app="$stage/Payload/QQGlassHelper.app"
if [ -e "$app" ]; then rm -rf "$app"; fi
ditto --noextattr --noqtn "$build_root/DerivedData/Build/Products/Release-iphoneos/QQGlassHelper.app" "$app"
# 保留上游 App Groups 权限，供侧载工具重签。
codesign --force --sign - --entitlements QQGlassHelper.entitlements --generate-entitlement-der "$app"
codesign --verify --strict "$app"
codesign -d --entitlements :- "$app" > "$build_root/embedded-entitlements.plist" 2>/dev/null
/usr/bin/python3 - "$app" "$output_path" "$build_root/embedded-entitlements.plist" <<'PY'
import pathlib,plistlib,sys,zipfile
app=pathlib.Path(sys.argv[1]);output=pathlib.Path(sys.argv[2])
entitlements=plistlib.loads(pathlib.Path(sys.argv[3]).read_bytes())
assert entitlements['com.apple.security.application-groups']==['group.com.example.wcduoglass']
with zipfile.ZipFile(output,'w',compression=zipfile.ZIP_DEFLATED,compresslevel=9) as archive:
    for path in sorted(app.rglob('*')):
        if path.is_file():archive.write(path,path.relative_to(app.parent.parent))
with zipfile.ZipFile(output) as archive:
    assert archive.testzip() is None
    info=plistlib.loads(archive.read('Payload/QQGlassHelper.app/Info.plist'))
    assert info['CFBundleIdentifier']=='com.ssdsl.qqglasshelper'
print(output)
PY
