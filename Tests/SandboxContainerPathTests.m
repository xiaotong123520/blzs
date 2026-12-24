#import <Foundation/Foundation.h>
#import "SandboxContainerPath.h"

static int checks;
static void Check(BOOL condition, NSString *message) {
    if (!condition) {
        fprintf(stderr, "FAIL: %s\n", message.UTF8String);
        exit(1);
    }
    checks++;
}

int main(void) {
    @autoreleasepool {
        NSString *prefix = @"/private/var/mobile/Containers/Data/Application/";
        NSString *target = [prefix stringByAppendingString:@"11111111-1111-1111-1111-111111111111"];
        NSString *own = [prefix stringByAppendingString:@"22222222-2222-2222-2222-222222222222"];
        NSString *other = [prefix stringByAppendingString:@"33333333-3333-3333-3333-333333333333"];
        NSString *bundle = @"tv.danmaku.bilianime";
        NSString *relative = [@"Library/Preferences/" stringByAppendingFormat:@"%@.plist", bundle];
        NSString *valid = [target stringByAppendingPathComponent:relative];
        NSString *(^resolve)(NSString *) = ^NSString *(NSString *path) {
            return GlassContainerFromPreferencePath(path, bundle, own);
        };
        Check([resolve(valid) isEqual:target], @"标准偏好路径可命中目标容器");
        Check([resolve([valid substringFromIndex:8]) isEqual:target], @"支持 /var 别名");
        NSArray *rejected = @[
            [own stringByAppendingFormat:@"/Documents/Backups/Bili/%@/11111111-1111-1111-1111-111111111111/OriginalSettings.plist", bundle],
            [own stringByAppendingFormat:@"/Documents/Backups/Bili/%@/transaction/dd_core_data.plist", bundle],
            [own stringByAppendingPathComponent:relative],
            [other stringByAppendingFormat:@"/Documents/Backups/%@/%@", bundle, relative],
            [target stringByAppendingFormat:@"/Library/Caches/%@.plist", bundle],
            [valid stringByAppendingString:@".backup"],
            [valid stringByAppendingString:@".invalid.plist"],
            [target stringByAppendingString:@"/Library/Preferences/com.other.app.plist"],
            [target stringByAppendingFormat:@"/Documents/../%@", relative],
            @"/private/var/containers/Bundle/Application/11111111-1111-1111-1111-111111111111/Library/Preferences/tv.danmaku.bilianime.plist",
            @"/private/var/mobile/Containers/Data/Application/not-a-uuid/Library/Preferences/tv.danmaku.bilianime.plist"
        ];
        for (NSString *path in rejected) Check(resolve(path) == nil, @"拒绝备份、自身容器或非标准证据");
        // 模拟 inode 从新到旧扫描：新备份在前，目标偏好文件在后。
        NSArray *candidates = @[rejected[0], rejected[1], rejected[3], valid];
        NSString *found = nil;
        for (NSString *candidate in candidates) {
            found = resolve(candidate);
            if (found) break;
        }
        Check([found isEqual:target], @"新生成的备份不会抢占真实目标");
        Check([GlassCanonicalDataContainer(target) isEqual:target], @"允许容器根");
        Check(GlassCanonicalDataContainer([target stringByAppendingString:@"/Documents"]) == nil, @"拒绝容器子目录冒充根");
        Check(GlassCanonicalDataContainer(@"/var/mobile") == nil, @"拒绝非容器目录");
        for (NSString *app in @[@"com.tencent.mqq", @"com.tencent.xin", @"com.bilibili.inter"]) {
            NSString *path = [target stringByAppendingFormat:@"/Library/Preferences/%@.plist", app];
            Check([GlassContainerFromPreferencePath(path, app, own) isEqual:target], @"QQ、微信、B 站国际版继续匹配标准偏好");
        }
        printf("SandboxContainerPathTests: %d checks passed\n", checks);
    }
    return 0;
}
