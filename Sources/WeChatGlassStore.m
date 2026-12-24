#import "GlassLocalization.h"
#import "WeChatGlassStore.h"
#import "Upstream/WCSandbox.h"
#import "Upstream/ExptInsert.h"
#import "Upstream/ExptStore.h"
#import <CommonCrypto/CommonDigest.h>
#import <sys/stat.h>

static NSDictionary *WCFailure(NSString *message) { return @{@"ok":@NO, @"message":message}; }
static NSString *WCIdentity(NSString *text) {
    NSData *data = [text dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, hash);
    NSMutableString *result = [NSMutableString string];
    for (NSUInteger i = 0; i < sizeof(hash); i++) [result appendFormat:@"%02x", hash[i]];
    return result;
}
NSString *WeChatGlassBackupRoot(void) {
    return [WCExptStore.backupRoot stringByDeletingLastPathComponent];
}
static NSString *WCOriginalPath(NSString *directory, NSString *key) {
    return [[WeChatGlassBackupRoot() stringByAppendingPathComponent:@"OriginalSettings"]
            stringByAppendingPathComponent:[WCIdentity([directory stringByAppendingFormat:@"/%@", key]) stringByAppendingString:@".plist"]];
}
static NSDictionary *WCOriginal(NSString *directory, NSString *key) {
    return [NSDictionary dictionaryWithContentsOfFile:WCOriginalPath(directory, key)];
}
static BOOL WCAllowedKey(NSString *key) {
    return [@[WCExptKeyLiquidGlass, WCExptKeyDuoSearch] containsObject:key];
}
static NSString *WCRoot(NSString *directory) {
    if (![directory hasPrefix:@"/"] ||
        ![directory.lastPathComponent isEqualToString:@"mmexpt"]) return nil;
    // 仅校验字面路径；标准化会改写有效的 /private/var 别名，造成实机误判。
    // 容器内部的符号链接仍由 WCValidate 逐级 lstat 拒绝。
    NSArray<NSString *> *components = [directory componentsSeparatedByString:@"/"];
    for (NSUInteger index = 1; index < components.count; index++) {
        NSString *component = components[index];
        if (!component.length && index == components.count - 1) continue;
        if (!component.length || [component isEqualToString:@"."] ||
            [component isEqualToString:@".."]) return nil;
    }
#if GLASS_STORE_TESTING
    NSString *fixture = NSProcessInfo.processInfo.environment[@"WECHAT_GLASS_FIXTURE"];
    if (fixture.length && [directory hasPrefix:[fixture stringByAppendingString:@"/"]]) return fixture;
#endif
    for (NSString *prefix in @[@"/private/var/mobile/Containers/Data/Application/", @"/var/mobile/Containers/Data/Application/",
                                @"/private/var/containers/Data/Application/", @"/var/containers/Data/Application/"]) {
        if (![directory hasPrefix:prefix]) continue;
        NSString *relative = [directory substringFromIndex:prefix.length];
        NSString *uuid = relative.pathComponents.firstObject;
        if ([[NSUUID alloc] initWithUUIDString:uuid]) return [prefix stringByAppendingString:uuid];
    }
    return nil;
}
// 检查账号目录及两个缓存文件，解析失败时不保存基线、不执行写入。
static BOOL WCValidate(NSString *directory, NSString **message) {
    NSString *root = WCRoot(directory);
    if (!root) { *message = GLText(@"请指定微信容器内的完整 mmexpt 账号目录"); return NO; }
    NSString *path = root;
    NSArray *components = [[directory substringFromIndex:root.length] pathComponents];
    NSMutableArray *paths = [NSMutableArray arrayWithObject:root];
    for (NSString *part in components) {
        if ([part isEqualToString:@"/"] || !part.length) continue;
        path = [path stringByAppendingPathComponent:part]; [paths addObject:path];
    }
    for (NSString *candidate in paths) {
        struct stat st;
        if (lstat(candidate.fileSystemRepresentation, &st) || !S_ISDIR(st.st_mode)) {
            *message = GLText(@"账号目录无法访问，或包含符号链接"); return NO;
        }
    }
    for (NSString *name in @[WCExptInsertKeyFile, WCExptInsertItemFile]) {
        NSString *file = [directory stringByAppendingPathComponent:name];
        struct stat st;
        if (lstat(file.fileSystemRepresentation, &st) || !S_ISREG(st.st_mode)) {
            *message = [NSString stringWithFormat:GLText(@"缺少可读取的 %@"), name]; return NO;
        }
        NSData *data = [WCExptStore readFile:file diagnostic:message];
        if (!data || ![WCExptInsert validateContainer:data]) {
            *message = [NSString stringWithFormat:GLText(@"%@ 的结构无法解析，已停止操作"), name]; return NO;
        }
    }
    return YES;
}
static NSDictionary *WCWithDirectory(NSString *directory, NSDictionary *(^operation)(void)) {
    NSString *root = WCRoot(directory);
    if (!root) return WCFailure(GLText(@"账号目录路径无效"));
    NSString *method = nil;
    int64_t token = WCGrantAccess(root, &method);
    if (token < 0) return WCFailure([NSString stringWithFormat:GLText(@"未取得微信数据访问权限。请检查连接设置里的 App Groups 或 hotd0g。%@"), method.length ? [@"\n" stringByAppendingString:method] : @""]);
    @try {
        NSString *message = nil;
        if (!WCValidate(directory, &message)) return WCFailure(message ?: GLText(@"缓存检查失败"));
        return operation();
    } @finally { WCReleaseAccess(token); }
}
NSDictionary *WeChatGlassDiscover(void) {
    NSString *diagnostic = nil;
    NSArray *directories = WCExptDirectories(&diagnostic);
    return @{@"ok":@(directories.count > 0), @"directories":directories ?: @[], @"diagnostic":diagnostic ?: @""};
}
NSDictionary *WeChatGlassInspect(NSString *directory) {
    return WCWithDirectory(directory, ^NSDictionary *{
        NSMutableDictionary *features = [NSMutableDictionary dictionary];
        for (NSString *key in @[WCExptKeyLiquidGlass, WCExptKeyDuoSearch]) {
            WCExptKeyState *state = [WCExptInsert stateForKey:key inDirectory:directory];
            BOOL readable = !state.exists || (state.itemBytes && state.value);
            features[key] = @{@"enabled":@(state.value.integerValue != 0), @"readable":@(readable),
                              @"exists":@(state.exists), @"canRestore":@(WCOriginal(directory,key) != nil),
                              @"error":readable ? @"" : GLText(@"该实验项存在，但未能读取有效值")};
        }
        return @{@"ok":@YES, @"directory":directory, @"features":features};
    });
}
static NSDictionary *WCChange(NSString *directory, NSString *key, BOOL enabled, BOOL restoreOnly) {
    if (!WCAllowedKey(key)) return WCFailure(GLText(@"不支持的微信开关"));
    return WCWithDirectory(directory, ^NSDictionary *{
        WCExptKeyState *before = [WCExptInsert stateForKey:key inDirectory:directory];
        if (before.exists && (!before.itemBytes || !before.value)) return WCFailure(GLText(@"当前实验项不完整，已停止修改"));
        NSDictionary *original = WCOriginal(directory,key);
        if (restoreOnly && !original) return WCFailure(GLText(@"这个账号还没有本工具保存的原始设置"));
        if (enabled && !original) {
            NSMutableDictionary *record = [@{@"directory":directory, @"key":key, @"existed":@(before.exists),
                                               @"exptId":before.exptId ?: @""} mutableCopy];
            if (before.itemBytes) record[@"itemBytes"] = before.itemBytes;
            NSString *path = WCOriginalPath(directory,key);
            NSError *error = nil;
            if (![NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent
                                       withIntermediateDirectories:YES attributes:nil error:&error] ||
                ![record writeToURL:[NSURL fileURLWithPath:path] error:&error]) return WCFailure(GLText(@"无法保存原始状态，已停止修改"));
            original = record;
        }
        NSString *folder = [[WCExptStore.backupRoot stringByAppendingPathComponent:WCIdentity(directory)]
                            stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        id previous = NSThread.currentThread.threadDictionary[@"GlassWeChatBackupOperation"];
        NSThread.currentThread.threadDictionary[@"GlassWeChatBackupOperation"] = folder;
        @try {
            WCExptInsertResult *result;
            BOOL restoring = !enabled && original;
            if (restoring) result = [WCExptInsert restoreKey:key exptId:original[@"exptId"]
                                                 itemBytes:original[@"existed"] && [original[@"existed"] boolValue] ? original[@"itemBytes"] : nil
                                                inDirectory:directory];
            else result = [WCExptInsert writeKey:key value:enabled ? @"1" : @"0" inDirectory:directory];
            if (!result.ok) return @{@"ok":@NO, @"message":GLText(@"微信设置写入失败，详情见日志"), @"log":result.log ?: @""};
            WCExptKeyState *after = [WCExptInsert stateForKey:key inDirectory:directory];
            BOOL verified = restoring ? ([original[@"existed"] boolValue] ?
                              (after.exists && [after.exptId isEqual:original[@"exptId"]] && [after.itemBytes isEqual:original[@"itemBytes"]]) : !after.exists)
                              : (after.value && (after.value.integerValue != 0) == enabled);
            if (!verified) return @{@"ok":@NO, @"message":GLText(@"写入后的开关状态校验未通过，请查看日志"), @"log":result.log ?: @""};
            if (restoring) [NSFileManager.defaultManager removeItemAtPath:WCOriginalPath(directory,key) error:nil];
            NSString *message = restoring ? GLText(@"已恢复修改前的设置，请重新启动微信") : enabled ? GLText(@"已开启，请重新启动微信") : GLText(@"已关闭，请重新启动微信");
            return @{@"ok":@YES, @"message":message, @"log":result.log ?: @""};
        } @finally {
            if (previous) NSThread.currentThread.threadDictionary[@"GlassWeChatBackupOperation"] = previous;
            else [NSThread.currentThread.threadDictionary removeObjectForKey:@"GlassWeChatBackupOperation"];
        }
    });
}
NSDictionary *WeChatGlassSetEnabled(NSString *directory, NSString *key, BOOL enabled) { return WCChange(directory,key,enabled,NO); }
NSDictionary *WeChatGlassRestoreOriginal(NSString *directory, NSString *key) { return WCChange(directory,key,NO,YES); }
