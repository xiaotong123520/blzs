#import <Foundation/Foundation.h>
#import "TaobaoGlassStore.h"
#import <sys/stat.h>

static NSUInteger checks = 0;
static void Check(BOOL condition, NSString *message) {
    if (!condition) { fprintf(stderr, "FAIL: %s\n", message.UTF8String); exit(1); }
    checks++;
}
static NSString *Storage = @"Documents/orange_storage";
static void WriteJSON(NSString *root, NSString *name, NSDictionary *file) {
    NSString *path = [[root stringByAppendingPathComponent:Storage] stringByAppendingPathComponent:name];
    [NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
    NSData *data = [NSJSONSerialization dataWithJSONObject:file options:NSJSONWritingPrettyPrinted | NSJSONWritingWithoutEscapingSlashes error:NULL];
    Check([data writeToFile:path atomically:YES], @"写入测试配置");
}
static NSMutableDictionary *ReadJSON(NSString *root, NSString *name) {
    NSData *data = [NSData dataWithContentsOfFile:[[root stringByAppendingPathComponent:Storage] stringByAppendingPathComponent:name]];
    return [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:NULL];
}
static void WritePrefs(NSString *root, NSString *version) {
    NSString *path = [root stringByAppendingPathComponent:@"Library/Preferences/com.taobao.taobao4iphone.plist"];
    [NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
    Check([@{@"orange_local_env": @{@"orange_local_env_app_version": version}, @"other": @"stay"} writeToFile:path atomically:YES], @"写入版本");
}
static NSDictionary *Config(NSDictionary *content) {
    return @{@"name": @"TBUIKitConfig", @"contentMd5": @"abc", @"resourceId": @"keep", @"content": content};
}
int main(void) { @autoreleasepool {
    NSString *base = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSString *root = [base stringByAppendingPathComponent:@"Taobao"], *backups = [base stringByAppendingPathComponent:@"Backups"];
    setenv("TB_GLASS_FIXTURE", root.UTF8String, 1);
    setenv("TB_GLASS_BACKUP_ROOT", backups.UTF8String, 1);
    NSString *configName = @"orange_config_21380790_0_TBUIKitConfig.json";
    NSString *launchName = @"orange_launch_configs_21380790_0.json";
    NSDictionary *launch = @{configName: Config(@{@"DeprecatedSystemTabV2": @"true", @"enableFontSettingsCache": @"true"}),
                             @"other.json": @{@"name": @"Other", @"marker": @"keep-me"}};
    WriteJSON(root, configName, Config(@{@"DeprecatedSystemTabV2": @"true", @"enableFontSettingsCache": @"true"}));
    WriteJSON(root, launchName, launch);
    WritePrefs(root, @"10.70.0");
    NSDictionary *snapshot = TaobaoGlassInspect(root);
    Check([snapshot[@"ok"] boolValue] && ![snapshot[@"enabled"] boolValue], @"识别未开启");
    Check([snapshot[@"version"] isEqual:@"10.70.0"], @"读取淘宝版本");
    Check([TaobaoGlassSetEnabled(root, YES)[@"ok"] boolValue], @"开启成功");
    NSDictionary *content = ReadJSON(root, configName)[@"content"];
    Check([content[@"DeprecatedSystemTabV2"] isEqual:@"false"] && [content[@"enableIPadCustomTabBar"] isEqual:@"false"] &&
          [content[@"enableFoldableCustomTabBar"] isEqual:@"false"] && [content[@"enableLiquidGlassOverlayTouchPriority"] isEqual:@"true"] &&
          [content[@"enablePreserveSystemTabbarContainer"] isEqual:@"true"] && [content[@"enableSystemTabBarStackedLayout"] isEqual:@"true"], @"六个字符串已写入");
    Check([content[@"enableFontSettingsCache"] isEqual:@"true"] && [ReadJSON(root, configName)[@"contentMd5"] isEqual:@"abc"] &&
          [ReadJSON(root, configName)[@"resourceId"] isEqual:@"keep"], @"保留无关字段和摘要");
    NSDictionary *launchContent = ReadJSON(root, launchName)[configName][@"content"];
    Check([launchContent[@"DeprecatedSystemTabV2"] isEqual:@"false"] && [ReadJSON(root, launchName)[@"other.json"][@"marker"] isEqual:@"keep-me"], @"启动缓存联动并保留其他组");
    NSString *launchText = [NSString stringWithContentsOfFile:[[root stringByAppendingPathComponent:Storage] stringByAppendingPathComponent:launchName] encoding:NSUTF8StringEncoding error:NULL];
    Check([launchText containsString:@"\"marker\" : \"keep-me\""] || [launchText containsString:@"\"marker\":\"keep-me\""], @"其他组文本仍在");
    NSString *alias = [root hasPrefix:@"/var/"] ? [@"/private" stringByAppendingString:root] : root;
    setenv("TB_GLASS_FIXTURE", alias.UTF8String, 1);
    Check([TaobaoGlassInspect(alias)[@"enabled"] boolValue] && [TaobaoGlassInspect(alias)[@"canRestore"] boolValue], @"/var 与 /private/var 共用记录");
    setenv("TB_GLASS_FIXTURE", root.UTF8String, 1);
    NSMutableDictionary *edited = ReadJSON(root, configName);
    edited[@"content"][@"serverLater"] = @"kept";
    edited[@"contentMd5"] = @"server-md5";
    WriteJSON(root, configName, edited);
    Check([TaobaoGlassRestoreOriginal(root)[@"ok"] boolValue], @"恢复原始设置");
    content = ReadJSON(root, configName)[@"content"];
    Check([content[@"DeprecatedSystemTabV2"] isEqual:@"true"] && content[@"enableIPadCustomTabBar"] == nil && [content[@"serverLater"] isEqual:@"kept"], @"只还原本工具的键");
    Check([ReadJSON(root, configName)[@"contentMd5"] isEqual:@"server-md5"], @"恢复后保留后来的摘要");
    Check([ReadJSON(root, launchName)[configName][@"content"][@"DeprecatedSystemTabV2"] isEqual:@"true"], @"启动缓存恢复原值");
    WritePrefs(root, @"10.1.0");
    Check([TaobaoGlassSetEnabled(root, YES)[@"ok"] boolValue] && [ReadJSON(root, configName)[@"content"][@"DeprecatedSystemTabV2"] isEqual:@"false"], @"其他版本结构兼容时允许开启");
    Check([ReadJSON(root, launchName)[configName][@"content"][@"DeprecatedSystemTabV2"] isEqual:@"false"], @"其他版本启动缓存同步");
    Check([TaobaoGlassRestoreOriginal(root)[@"ok"] boolValue], @"其他版本仍可恢复");
    WritePrefs(root, @"10.69.16");
    NSData *configNow = [NSData dataWithContentsOfFile:[[root stringByAppendingPathComponent:Storage] stringByAppendingPathComponent:configName]];
    setenv("TB_GLASS_FAIL_WRITE_SUFFIX", launchName.UTF8String, 1);
    Check(![TaobaoGlassSetEnabled(root, YES)[@"ok"] boolValue], @"第二文件失败");
    Check([[NSData dataWithContentsOfFile:[[root stringByAppendingPathComponent:Storage] stringByAppendingPathComponent:configName]] isEqual:configNow], @"失败后回滚已写文件");
    unsetenv("TB_GLASS_FAIL_WRITE_SUFFIX");
    setenv("TB_GLASS_RACE_RELATIVE", [Storage stringByAppendingPathComponent:configName].UTF8String, 1);
    Check(![TaobaoGlassSetEnabled(root, YES)[@"ok"] boolValue], @"并发变化时停止");
    unsetenv("TB_GLASS_RACE_RELATIVE");
    WriteJSON(root, configName, Config(@{@"DeprecatedSystemTabV2": @"true", @"enableFontSettingsCache": @"true"}));
    Check([TaobaoGlassSetEnabled(root, YES)[@"ok"] boolValue] && [TaobaoGlassSetEnabled(root, NO)[@"ok"] boolValue], @"开关往返");
    Check([ReadJSON(root, configName)[@"content"][@"DeprecatedSystemTabV2"] isEqual:@"true"], @"关闭写回自绘底栏");
    NSDictionary *bad = Config(@{@"DeprecatedSystemTabV2": @1});
    WriteJSON(root, configName, bad);
    NSData *badBefore = [NSData dataWithContentsOfFile:[[root stringByAppendingPathComponent:Storage] stringByAppendingPathComponent:configName]];
    Check(![TaobaoGlassSetEnabled(root, YES)[@"ok"] boolValue] && [[NSData dataWithContentsOfFile:[[root stringByAppendingPathComponent:Storage] stringByAppendingPathComponent:configName]] isEqual:badBefore], @"拒绝数字类型");
    Check(![TaobaoGlassInspect([root stringByAppendingPathComponent:@"../Taobao"])[@"ok"] boolValue], @"拒绝路径跳转");
    NSString *external = [base stringByAppendingPathComponent:@"external.json"];
    NSString *configPath = [[root stringByAppendingPathComponent:Storage] stringByAppendingPathComponent:configName];
    [NSFileManager.defaultManager removeItemAtPath:configPath error:NULL];
    [@"{\"name\":\"TBUIKitConfig\"}" writeToFile:external atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    [NSFileManager.defaultManager createSymbolicLinkAtPath:configPath withDestinationPath:external error:NULL];
    NSData *externalBefore = [NSData dataWithContentsOfFile:external];
    Check(![TaobaoGlassSetEnabled(root, YES)[@"ok"] boolValue] && [[NSData dataWithContentsOfFile:external] isEqual:externalBefore], @"拒绝符号链接");
    [NSFileManager.defaultManager removeItemAtPath:base error:NULL];
    printf("Taobao file tests: %lu checks passed\n", (unsigned long)checks);
} return 0; }
