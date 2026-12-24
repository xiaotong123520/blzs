#!/bin/bash
set -euo pipefail
project_root="$(cd "$(dirname "$0")" && pwd)"
build_root="${QQGLASS_BUILD_ROOT:-$project_root/.build}"
mkdir -p "$build_root"
cd "$project_root"
xcrun swiftc -D MESSENGER_GLASS_TESTING Sources/Localization.swift Sources/MessengerOverrides.swift Sources/MessengerGlassStore.swift Tests/MessengerTests.swift -o "$build_root/messenger-tests"
"$build_root/messenger-tests"
xcrun swiftc -D FACEBOOK_GLASS_TESTING Sources/Localization.swift Sources/FacebookOverrides.swift Sources/FacebookGlassStore.swift \
  Tests/FacebookTests.swift -o "$build_root/facebook-tests"
"$build_root/facebook-tests"
xcrun swiftc -D INSTAGRAM_GLASS_TESTING Sources/Localization.swift Sources/InstagramConfiguration.swift Sources/InstagramOverrides.swift Sources/InstagramGlassStore.swift \
  Tests/InstagramTests.swift -o "$build_root/instagram-tests"
"$build_root/instagram-tests"
xcrun swiftc Sources/Localization.swift Sources/BiliConfiguration.swift Tests/BiliConfigurationTests.swift -o "$build_root/bili-configuration-tests"
"$build_root/bili-configuration-tests"
xcrun swiftc -D BILI_GLASS_TESTING Sources/Localization.swift Sources/BiliConfiguration.swift Sources/BiliDevice.swift \
  Sources/BiliGlassStore.swift Tests/BiliFileTests.swift -o "$build_root/bili-file-tests"
"$build_root/bili-file-tests"
# TikTok 编码和事务测试仅运行本地 SQLite 与合成配置。
xcrun clang -O2 -DZSTD_DISABLE_ASM=1 -c Sources/Vendor/Zstd/zstd.c -o "$build_root/zstd-host.o"
xcrun clang -fobjc-arc -fblocks -DTIKTOK_CODEC_TESTING=1 -Wno-incompatible-pointer-types -I Sources \
  -c Sources/TikTokCodec.m -o "$build_root/tiktok-codec.o"
xcrun clang -fobjc-arc -fblocks -DTIKTOK_CODEC_TESTING=1 -Wno-incompatible-pointer-types -I Sources \
  Tests/TikTokCodecTests.m "$build_root/tiktok-codec.o" "$build_root/zstd-host.o" \
  -framework Foundation -o "$build_root/tiktok-codec-tests"
"$build_root/tiktok-codec-tests" "$build_root/tiktok-fixture.ttzip"
xcrun swiftc -D TIKTOK_GLASS_TESTING -import-objc-header Tests/TikTokTestBridge.h -I Sources \
  Sources/Localization.swift Sources/TikTokGlassStore.swift Tests/TikTokFileTests.swift "$build_root/tiktok-codec.o" \
  "$build_root/zstd-host.o" -lsqlite3 -o "$build_root/tiktok-file-tests"
"$build_root/tiktok-file-tests" "$build_root/tiktok-fixture.ttzip"
"$build_root/tiktok-file-tests" "$build_root/tiktok-fixture.ttzip.bplist"
"$build_root/tiktok-file-tests" "$build_root/tiktok-fixture.ttzip" --startup=same
"$build_root/tiktok-file-tests" "$build_root/tiktok-fixture.ttzip.bplist" --startup=same
xcrun swiftc -D TIKTOK_GLASS_TESTING -import-objc-header Tests/TikTokTestBridge.h -I Sources \
  Sources/Localization.swift Sources/TikTokGlassStore.swift Tests/TikTokPlaceholderTests.swift "$build_root/tiktok-codec.o" \
  "$build_root/zstd-host.o" -lsqlite3 -o "$build_root/tiktok-placeholder-tests"
"$build_root/tiktok-placeholder-tests" "$build_root/tiktok-fixture.ttzip"
"$build_root/tiktok-placeholder-tests" "$build_root/tiktok-fixture.ttzip.bplist"
xcrun swiftc -D TIKTOK_GLASS_TESTING -import-objc-header Tests/TikTokTestBridge.h -I Sources \
  Sources/Localization.swift Sources/TikTokGlassStore.swift Tests/TikTokClearedCacheTests.swift "$build_root/tiktok-codec.o" \
  "$build_root/zstd-host.o" -lsqlite3 -o "$build_root/tiktok-cleared-cache-tests"
"$build_root/tiktok-cleared-cache-tests" "$build_root/tiktok-fixture.ttzip"
"$build_root/tiktok-cleared-cache-tests" "$build_root/tiktok-fixture.ttzip.bplist"
xcrun clang -fobjc-arc -fblocks -I Sources Tests/SandboxContainerPathTests.m \
  -framework Foundation -o "$build_root/sandbox-container-tests"
"$build_root/sandbox-container-tests"
# 用临时文件和授权接口替身测试，不调用 worse_query 或 hotd0g 的设备授权实现。
xcrun clang -fobjc-arc -fblocks -DQQ_GLASS_TESTING=1 -Wno-deprecated-declarations \
  -I Sources -I Sources/Upstream Sources/QQMMKV.m Sources/QQGlassStore.m \
  Tests/SandboxStubs.m Tests/FileTests.m -framework Foundation -lz -o "$build_root/file-tests"
"$build_root/file-tests" "$project_root/Resources"
xcrun clang -fobjc-arc -fblocks -DGLASS_STORE_TESTING=1 -Wno-deprecated-declarations \
  -Wno-incompatible-pointer-types -I Sources -I Sources/Upstream \
  Sources/WeChatGlassStore.m Sources/Upstream/ExptStore.m Sources/Upstream/ExptInsert.m \
  Sources/Upstream/PBWire.m Tests/SandboxStubs.m Tests/WeChatFileTests.m \
  -framework Foundation -o "$build_root/wechat-file-tests"
"$build_root/wechat-file-tests"
xcrun clang -fobjc-arc -fblocks -DX_GLASS_TESTING=1 -Wno-deprecated-declarations \
  -Wno-incompatible-pointer-types -I Sources -I Sources/Upstream \
  Sources/XFeatureArchive.m Sources/XGlassStore.m Tests/SandboxStubs.m Tests/XFileTests.m \
  -framework Foundation -o "$build_root/x-file-tests"
"$build_root/x-file-tests"
xcrun clang -fobjc-arc -fblocks -DJD_GLASS_TESTING=1 -Wno-deprecated-declarations \
  -I Sources -I Sources/Upstream Sources/JDGlassStore.m Tests/SandboxStubs.m Tests/JDFileTests.m \
  -framework Foundation -o "$build_root/jd-file-tests"
"$build_root/jd-file-tests"
xcrun clang -fobjc-arc -fblocks -DWB_GLASS_TESTING=1 -Wno-deprecated-declarations \
  -I Sources -I Sources/Upstream Sources/WeiboGlassStore.m Tests/SandboxStubs.m Tests/WeiboFileTests.m \
  -framework Foundation -o "$build_root/weibo-file-tests"
"$build_root/weibo-file-tests"
xcrun clang -fobjc-arc -fblocks -DTB_GLASS_TESTING=1 -Wno-deprecated-declarations \
  -I Sources -I Sources/Upstream Sources/TaobaoGlassStore.m Tests/SandboxStubs.m Tests/TaobaoFileTests.m \
  -framework Foundation -o "$build_root/taobao-file-tests"
"$build_root/taobao-file-tests"
# hotd0g 书签改写与路径判定；只测试纯逻辑，不执行 XPC 或沙盒授权。
xcrun clang -fobjc-arc -fblocks -Wno-deprecated-declarations \
  -I Sources -I Sources/Upstream Tests/WQHotdogTests.m \
  -framework Foundation -o "$build_root/hotdog-tests"
"$build_root/hotdog-tests"
xcrun clang -fobjc-arc -Wno-deprecated-declarations \
  -I Sources -I Sources/Upstream Tests/WCSandboxRoutingTests.m \
  -framework Foundation -o "$build_root/sandbox-routing-tests"
"$build_root/sandbox-routing-tests"
