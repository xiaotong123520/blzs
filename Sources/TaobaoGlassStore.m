#import "GlassLocalization.h"
#import "TaobaoGlassStore.h"
#import "Upstream/WCSandbox.h"
#import <CommonCrypto/CommonDigest.h>
#import <sys/stat.h>
#import <TargetConditionals.h>

static NSString *const TBStorage = @"Documents/orange_storage";
static NSString *const TBPrefs = @"Library/Preferences/com.taobao.taobao4iphone.plist";
static NSString *const TBConfigName = @"TBUIKitConfig";

static NSArray<NSString *> *TBKeys(void) {
    return @[@"DeprecatedSystemTabV2", @"enableIPadCustomTabBar", @"enableFoldableCustomTabBar",
             @"enableLiquidGlassOverlayTouchPriority", @"enablePreserveSystemTabbarContainer",
             @"enableSystemTabBarStackedLayout"];
}
static NSDictionary<NSString *, NSString *> *TBEnableMap(void) {
    return @{@"DeprecatedSystemTabV2": @"false", @"enableIPadCustomTabBar": @"false",
             @"enableFoldableCustomTabBar": @"false", @"enableLiquidGlassOverlayTouchPriority": @"true",
             @"enablePreserveSystemTabbarContainer": @"true", @"enableSystemTabBarStackedLayout": @"true"};
}
static NSDictionary<NSString *, NSString *> *TBDisableMap(void) {
    return @{@"DeprecatedSystemTabV2": @"true", @"enableIPadCustomTabBar": @"true",
             @"enableFoldableCustomTabBar": @"false", @"enableLiquidGlassOverlayTouchPriority": @"true",
             @"enablePreserveSystemTabbarContainer": @"true", @"enableSystemTabBarStackedLayout": @"true"};
}
static NSDictionary *TBFailure(NSString *message) { return @{@"ok": @NO, @"message": message ?: GLText(@"淘宝操作失败")}; }
static NSString *TBIdentity(NSString *root) { return [root hasPrefix:@"/private/var/"] ? [root substringFromIndex:8] : root; }
static NSString *TBNormalize(NSString *root) {
    if (!root.length) return nil;
    if ([root hasSuffix:@"/"]) root = [root substringToIndex:root.length - 1];
#if TB_GLASS_TESTING
    if ([root isEqual:NSProcessInfo.processInfo.environment[@"TB_GLASS_FIXTURE"]]) return root;
#endif
    for (NSString *prefix in @[@"/private/var/mobile/Containers/Data/Application/", @"/var/mobile/Containers/Data/Application/"]) {
        if (![root hasPrefix:prefix]) continue;
        NSString *uuid = [root substringFromIndex:prefix.length];
        if (uuid.length == 36 && [[NSUUID alloc] initWithUUIDString:uuid]) return root;
    }
    return nil;
}
static BOOL TBSafePath(NSString *root, NSString *path) {
    if (![path hasPrefix:[root stringByAppendingString:@"/"]]) return NO;
    NSString *cursor = root;
    struct stat st;
    if (lstat(root.fileSystemRepresentation, &st) || !S_ISDIR(st.st_mode)) return NO;
    for (NSString *part in [[path substringFromIndex:root.length + 1] pathComponents]) {
        cursor = [cursor stringByAppendingPathComponent:part];
        if (lstat(cursor.fileSystemRepresentation, &st) || S_ISLNK(st.st_mode)) return NO;
    }
    return YES;
}
static NSData *TBRead(NSString *root, NSString *relative) {
    NSString *path = [root stringByAppendingPathComponent:relative];
    struct stat st;
    if (!TBSafePath(root, path) || lstat(path.fileSystemRepresentation, &st) || !S_ISREG(st.st_mode) || st.st_size < 2 || st.st_size > 16 * 1024 * 1024) return nil;
    return [NSData dataWithContentsOfFile:path];
}
static NSMutableDictionary *TBParse(NSData *data) {
    id value = data ? [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:NULL] : nil;
    return [value isKindOfClass:NSMutableDictionary.class] ? value : nil;
}
static NSData *TBEncode(id object) {
    if (!object) return nil;
    return [NSJSONSerialization dataWithJSONObject:object options:NSJSONWritingPrettyPrinted | NSJSONWritingWithoutEscapingSlashes error:NULL];
}
static NSUInteger TBValueStart(NSString *text, NSUInteger index) {
    NSCharacterSet *space = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    while (index < text.length && [space characterIsMember:[text characterAtIndex:index]]) index++;
    if (index >= text.length || [text characterAtIndex:index] != ':') return NSNotFound;
    index++;
    while (index < text.length && [space characterIsMember:[text characterAtIndex:index]]) index++;
    return index;
}
static BOOL TBObjectRange(NSString *text, NSUInteger open, NSRange *range) {
    if (open >= text.length || [text characterAtIndex:open] != '{') return NO;
    NSInteger depth = 0;
    BOOL inString = NO, escape = NO;
    for (NSUInteger i = open; i < text.length; i++) {
        unichar c = [text characterAtIndex:i];
        if (inString) {
            if (escape) { escape = NO; continue; }
            if (c == '\\') { escape = YES; continue; }
            if (c == '"') inString = NO;
            continue;
        }
        if (c == '"') { inString = YES; continue; }
        if (c == '{') depth++;
        else if (c == '}') {
            depth--;
            if (depth == 0) { *range = NSMakeRange(open, i - open + 1); return YES; }
        }
    }
    return NO;
}
static NSDictionary *TBSnapshot(NSDictionary *content) {
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    for (NSString *key in TBKeys()) {
        id value = content[key];
        if ([value isKindOfClass:NSString.class]) values[key] = value;
    }
    return values;
}
static BOOL TBApply(NSMutableDictionary *root, NSDictionary *baseline, BOOL enabled, BOOL restore, NSString **error) {
    if (![root[@"name"] isEqual:TBConfigName]) { if (error) *error = GLText(@"淘宝界面配置名称不匹配，未进行修改"); return NO; }
    NSMutableDictionary *content = root[@"content"];
    if (![content isKindOfClass:NSMutableDictionary.class]) { if (error) *error = GLText(@"淘宝界面配置缺少内容，未进行修改"); return NO; }
    NSDictionary *wanted = enabled ? TBEnableMap() : TBDisableMap();
    for (NSString *key in TBKeys()) {
        id current = content[key];
        if (current && ![current isKindOfClass:NSString.class]) { if (error) *error = GLText(@"淘宝灰度值不是字符串，未进行修改"); return NO; }
        if (restore) {
            id previous = baseline[key];
            if ([previous isKindOfClass:NSString.class]) content[key] = previous;
            else [content removeObjectForKey:key];
        } else content[key] = wanted[key];
    }
    return YES;
}
static NSData *TBRewriteObject(NSData *data, NSDictionary *baseline, BOOL enabled, BOOL restore, NSString **error) {
    NSMutableDictionary *root = TBParse(data);
    if (!TBApply(root, baseline, enabled, restore, error)) return nil;
    NSData *encoded = TBEncode(root);
    if (!encoded && error) *error = GLText(@"淘宝界面配置无法编码，未进行修改");
    return encoded;
}
static NSData *TBRewriteLaunch(NSData *data, NSString *filename, NSDictionary *baseline, BOOL enabled, BOOL restore, NSString **error) {
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!text) { if (error) *error = GLText(@"淘宝启动缓存无法读取，未进行修改"); return nil; }
    NSString *needle = [NSString stringWithFormat:@"\"%@\"", filename];
    NSMutableArray<NSNumber *> *opens = [NSMutableArray array];
    NSRange search = NSMakeRange(0, text.length);
    while (search.location < text.length) {
        NSRange found = [text rangeOfString:needle options:0 range:search];
        if (found.location == NSNotFound) break;
        NSUInteger value = TBValueStart(text, NSMaxRange(found));
        if (value != NSNotFound && value < text.length && [text characterAtIndex:value] == '{') [opens addObject:@(value)];
        NSUInteger next = NSMaxRange(found);
        if (next >= text.length) break;
        search = NSMakeRange(next, text.length - next);
    }
    if (opens.count != 1) { if (error) *error = opens.count ? GLText(@"淘宝启动缓存里的界面配置不唯一，未进行修改") : GLText(@"淘宝启动缓存没有界面配置，未进行修改"); return nil; }
    NSRange objectRange;
    if (!TBObjectRange(text, opens[0].unsignedIntegerValue, &objectRange)) { if (error) *error = GLText(@"淘宝启动缓存对象不完整，未进行修改"); return nil; }
    NSData *updated = TBRewriteObject([[text substringWithRange:objectRange] dataUsingEncoding:NSUTF8StringEncoding], baseline, enabled, restore, error);
    if (!updated) return nil;
    NSString *replacement = [[NSString alloc] initWithData:updated encoding:NSUTF8StringEncoding];
    return [[text stringByReplacingCharactersInRange:objectRange withString:replacement] dataUsingEncoding:NSUTF8StringEncoding];
}
static BOOL TBEnabled(NSDictionary *content) {
    for (NSString *key in TBKeys()) if (![content[key] isEqual:TBEnableMap()[key]]) return NO;
    return YES;
}
static NSArray<NSDictionary *> *TBPairs(NSString *root) {
    NSString *directory = [root stringByAppendingPathComponent:TBStorage];
    if (!TBSafePath(root, directory)) return nil;
    NSRegularExpression *pattern = [NSRegularExpression regularExpressionWithPattern:@"^orange_config_([0-9]+)_([0-9]+)_TBUIKitConfig\\.json$" options:0 error:NULL];
    NSMutableArray *pairs = [NSMutableArray array];
    for (NSString *name in [[NSFileManager.defaultManager contentsOfDirectoryAtPath:directory error:NULL] sortedArrayUsingSelector:@selector(compare:)]) {
        NSTextCheckingResult *match = [pattern firstMatchInString:name options:0 range:NSMakeRange(0, name.length)];
        if (!match) continue;
        NSString *launch = [NSString stringWithFormat:@"orange_launch_configs_%@_%@.json",
                            [name substringWithRange:[match rangeAtIndex:1]], [name substringWithRange:[match rangeAtIndex:2]]];
        NSString *configRelative = [TBStorage stringByAppendingPathComponent:name];
        NSString *launchRelative = [TBStorage stringByAppendingPathComponent:launch];
        if (!TBRead(root, launchRelative)) continue;
        [pairs addObject:@{@"config": configRelative, @"launch": launchRelative, @"name": name}];
    }
    return pairs;
}
static NSString *TBVersion(NSString *root) {
    NSDictionary *prefs = [NSDictionary dictionaryWithContentsOfFile:[root stringByAppendingPathComponent:TBPrefs]];
    NSDictionary *environment = [prefs[@"orange_local_env"] isKindOfClass:NSDictionary.class] ? prefs[@"orange_local_env"] : nil;
    id version = environment[@"orange_local_env_app_version"];
    if (![version isKindOfClass:NSString.class]) version = prefs[@"sd_version"];
    return [version isKindOfClass:NSString.class] && [version length] ? version : GLText(@"未知");
}
NSString *TaobaoGlassBackupRoot(void) {
#if TB_GLASS_TESTING
    NSString *fixture = NSProcessInfo.processInfo.environment[@"TB_GLASS_BACKUP_ROOT"];
    if (fixture.length) return fixture;
#endif
    return [[NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject] stringByAppendingPathComponent:@"Backups/Taobao"];
}
static NSString *TBBaseline(NSString *root) {
    NSData *data = [TBIdentity(root) dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, hash);
    NSMutableString *name = [NSMutableString string];
    for (NSUInteger i = 0; i < sizeof(hash); i++) [name appendFormat:@"%02x", hash[i]];
    return [[TaobaoGlassBackupRoot() stringByAppendingPathComponent:@"OriginalSettings"] stringByAppendingPathComponent:[name stringByAppendingString:@".plist"]];
}
static BOOL TBSave(NSDictionary *record, NSString *path) {
    if (![NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL]) return NO;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:record format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    return data && [data writeToFile:path options:NSDataWritingAtomic error:NULL];
}
static BOOL TBWrite(NSData *data, NSString *root, NSString *relative, BOOL rollback) {
    NSString *path = [root stringByAppendingPathComponent:relative];
    if (!TBSafePath(root, path)) return NO;
#if TB_GLASS_TESTING
    NSString *fail = NSProcessInfo.processInfo.environment[@"TB_GLASS_FAIL_WRITE_SUFFIX"];
    if (!rollback && fail.length && [relative hasSuffix:fail]) return NO;
#endif
    NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:path error:NULL];
    if (!attributes || ![data writeToFile:path options:NSDataWritingAtomic error:NULL]) return NO;
    NSMutableDictionary *kept = [NSMutableDictionary dictionary];
    if (attributes[NSFilePosixPermissions]) kept[NSFilePosixPermissions] = attributes[NSFilePosixPermissions];
#if TARGET_OS_IPHONE
    if (attributes[NSFileProtectionKey]) kept[NSFileProtectionKey] = attributes[NSFileProtectionKey];
#endif
    return [NSFileManager.defaultManager setAttributes:kept ofItemAtPath:path error:NULL] && [TBRead(root, relative) isEqual:data];
}
static NSDictionary *TBWithRoot(NSString *container, NSDictionary *(^operation)(NSString *)) {
    NSString *root = TBNormalize(container);
    if (!root) return TBFailure(GLText(@"淘宝数据容器路径无效"));
    NSString *method = nil;
    int64_t token = WCGrantAccess(root, &method);
    if (token < 0) return TBFailure([NSString stringWithFormat:GLText(@"未取得淘宝文件访问权限。请检查连接设置里的 App Groups 或 hotd0g。%@"), method.length ? [@"\n" stringByAppendingString:method] : @""]);
    @try { return operation(root); }
    @finally { WCReleaseAccess(token); }
}
NSDictionary *TaobaoGlassDiscover(void) {
    NSString *diagnostic = nil;
    NSString *root = GlassDataContainerForBundleIdentifier(@"com.taobao.taobao4iphone", &diagnostic);
    return @{@"ok": @(root.length > 0), @"container": root ?: @"", @"diagnostic": diagnostic ?: @""};
}
NSDictionary *TaobaoGlassInspect(NSString *container) {
    return TBWithRoot(container, ^NSDictionary *(NSString *root) {
        NSArray *pairs = TBPairs(root);
        if (!pairs.count) return TBFailure(GLText(@"未找到淘宝界面配置，请先打开淘宝首页一次，再完全退出后刷新"));
        BOOL enabled = YES;
        for (NSDictionary *pair in pairs) {
            NSMutableDictionary *config = TBParse(TBRead(root, pair[@"config"]));
            NSDictionary *content = [config[@"content"] isKindOfClass:NSDictionary.class] ? config[@"content"] : nil;
            if (![config[@"name"] isEqual:TBConfigName] || !content) return TBFailure(GLText(@"淘宝界面配置结构不兼容，未进行修改"));
            if (!TBEnabled(content)) enabled = NO;
        }
        NSString *version = TBVersion(root);
        return @{@"ok": @YES, @"container": root, @"version": version, @"enabled": @(enabled),
                 @"canRestore": @([NSFileManager.defaultManager fileExistsAtPath:TBBaseline(root)])};
    });
}
static NSDictionary *TBChange(NSString *container, BOOL enabled, BOOL restore) {
    return TBWithRoot(container, ^NSDictionary *(NSString *root) {
        NSArray *pairs = TBPairs(root);
        if (!pairs.count) return TBFailure(GLText(@"未找到淘宝界面配置，请先打开淘宝首页一次，再完全退出后刷新"));
        NSMutableArray *records = [NSMutableArray array];
        for (NSDictionary *pair in pairs) {
            NSData *configData = TBRead(root, pair[@"config"]);
            NSData *launchData = TBRead(root, pair[@"launch"]);
            NSMutableDictionary *config = TBParse(configData);
            if (!configData || !launchData || !config) return TBFailure(GLText(@"淘宝配置无法解析，未进行修改"));
            [records addObject:@{@"pair": pair, @"config": configData, @"launch": launchData, @"parsed": config}];
        }
        NSString *baselinePath = TBBaseline(root);
        NSDictionary *baseline = [NSDictionary dictionaryWithContentsOfFile:baselinePath];
        if (!baseline && [NSFileManager.defaultManager fileExistsAtPath:baselinePath]) return TBFailure(GLText(@"淘宝原始备份已损坏，未进行修改"));
        if (restore && !baseline) return TBFailure(GLText(@"尚未保存淘宝原始设置"));
        if (!baseline) {
            NSMutableDictionary *saved = [NSMutableDictionary dictionary];
            for (NSDictionary *record in records) {
                NSDictionary *content = record[@"parsed"][@"content"];
                saved[record[@"pair"][@"name"]] = [content isKindOfClass:NSDictionary.class] ? TBSnapshot(content) : @{};
            }
            baseline = @{@"container": TBIdentity(root), @"groups": saved};
            if (!TBSave(baseline, baselinePath)) return TBFailure(GLText(@"无法保存淘宝原始设置，已停止修改"));
        }
        NSDictionary *groups = [baseline[@"groups"] isKindOfClass:NSDictionary.class] ? baseline[@"groups"] : nil;
        if (![baseline[@"container"] isEqual:TBIdentity(root)] || !groups) return TBFailure(GLText(@"淘宝原始备份无效"));
        NSMutableArray *outputs = [NSMutableArray array];
        NSMutableArray *raws = [NSMutableArray array];
        NSMutableArray *paths = [NSMutableArray array];
        NSString *applyError = nil;
        for (NSDictionary *record in records) {
            NSDictionary *original = [groups[record[@"pair"][@"name"]] isKindOfClass:NSDictionary.class] ? groups[record[@"pair"][@"name"]] : @{};
            NSData *configOut = TBRewriteObject(record[@"config"], original, enabled, restore, &applyError);
            NSData *launchOut = TBRewriteLaunch(record[@"launch"], record[@"pair"][@"name"], original, enabled, restore, &applyError);
            if (!configOut || !launchOut) return TBFailure(applyError ?: GLText(@"淘宝配置无法更新，未进行修改"));
            [paths addObject:record[@"pair"][@"config"]]; [raws addObject:record[@"config"]]; [outputs addObject:configOut];
            [paths addObject:record[@"pair"][@"launch"]]; [raws addObject:record[@"launch"]]; [outputs addObject:launchOut];
        }
        NSString *history = [[TaobaoGlassBackupRoot() stringByAppendingPathComponent:@"History"] stringByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingString:@".plist"]];
        if (!TBSave(@{@"container": TBIdentity(root), @"paths": paths, @"files": raws}, history)) return TBFailure(GLText(@"淘宝操作备份失败"));
#if TB_GLASS_TESTING
        NSString *race = NSProcessInfo.processInfo.environment[@"TB_GLASS_RACE_RELATIVE"];
        if (race.length) {
            NSMutableData *raced = [TBRead(root, race) mutableCopy] ?: [NSMutableData data];
            [raced appendData:[@" " dataUsingEncoding:NSUTF8StringEncoding]];
            [raced writeToFile:[root stringByAppendingPathComponent:race] atomically:YES];
        }
#endif
        for (NSUInteger i = 0; i < paths.count; i++) if (![TBRead(root, paths[i]) isEqual:raws[i]]) return TBFailure(GLText(@"淘宝正在更新文件，请完全退出后重试"));
        for (NSUInteger i = 0; i < paths.count; i++) {
            if ([outputs[i] isEqual:raws[i]]) continue;
            if (!TBWrite(outputs[i], root, paths[i], NO)) {
                BOOL recovered = YES;
                for (NSUInteger j = 0; j <= i; j++) if (![TBRead(root, paths[j]) isEqual:raws[j]] && !TBWrite(raws[j], root, paths[j], YES)) recovered = NO;
                return TBFailure(recovered ? GLText(@"淘宝写入失败，已回滚本次修改") : GLText(@"淘宝写入失败，请从操作备份恢复文件"));
            }
        }
        return @{@"ok": @YES, @"message": restore ? GLText(@"已恢复淘宝原始界面配置") : enabled ? GLText(@"已写入淘宝系统底栏配置，请重新打开淘宝") : GLText(@"已关闭淘宝系统底栏配置，请重新打开淘宝")};
    });
}
NSDictionary *TaobaoGlassSetEnabled(NSString *container, BOOL enabled) { return TBChange(container, enabled, NO); }
NSDictionary *TaobaoGlassRestoreOriginal(NSString *container) { return TBChange(container, NO, YES); }
