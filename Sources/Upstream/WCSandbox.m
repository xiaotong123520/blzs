#import "../GlassLocalization.h"
//
//  WCSandbox.m
//

#import "WCSandbox.h"
#import "worse_query.h"
#import "WQHotdog.h"
#import "../SandboxContainerPath.h"

#include <dlfcn.h>
#include <xpc/xpc.h>
#include <sys/stat.h>
#include <sys/mount.h>
#include <sys/fsgetpath.h>
#include <sys/sysctl.h>
#include <dirent.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <errno.h>
#include <stdarg.h>
#include <objc/message.h>
#include <objc/runtime.h>

static NSString *const kDefaultGroup = @"group.com.example.wcduoglass";
static NSString *const kSandboxRoutePreference = @"GlassSandboxAccessRoute";
static const NSUInteger kSandboxLogLineLimit = 500;

#pragma mark - Logging

static NSMutableArray<NSString *> *gSandboxLogLines;
static NSLock *gSandboxLogLock;

static void WCSandboxLogStorage(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        gSandboxLogLines = [NSMutableArray array];
        gSandboxLogLock = [NSLock new];
    });
}

void WCSandboxLog(NSString *format, ...) {
    if (!format.length) return;
    va_list args;
    va_start(args, format);
    NSString *line = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    if (!line.length) return;
    WCSandboxLogStorage();
    [gSandboxLogLock lock];
    // 连续相同日志合并 ×N，不刷屏。
    NSString *last = gSandboxLogLines.lastObject;
    if (last && ([last isEqualToString:line] ||
                 [last hasPrefix:[line stringByAppendingString:@"（×"]])) {
        static NSUInteger repeatCount;
        repeatCount++;
        gSandboxLogLines[gSandboxLogLines.count - 1] =
            [NSString stringWithFormat:@"%@（×%lu）", line, (unsigned long)(repeatCount + 1)];
        [gSandboxLogLock unlock];
        return;
    }
    [gSandboxLogLines addObject:line];
    while (gSandboxLogLines.count > kSandboxLogLineLimit) [gSandboxLogLines removeObjectAtIndex:0];
    [gSandboxLogLock unlock];
}

NSString *WCSandboxLogText(void) {
    WCSandboxLogStorage();
    [gSandboxLogLock lock];
    NSArray<NSString *> *lines = [gSandboxLogLines copy];
    [gSandboxLogLock unlock];
    return [lines componentsJoinedByString:@"\n"];
}

#pragma mark - Entitlements

static id WCCopyEntitlement(NSString *key) {
    void *security = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_NOW);
    if (!security) return nil;
    typedef void *(*create_fn)(CFAllocatorRef);
    typedef CFTypeRef (*copy_fn)(void *, CFStringRef, CFErrorRef *);
    create_fn createTask = (create_fn)dlsym(security, "SecTaskCreateFromSelf");
    copy_fn copyValue = (copy_fn)dlsym(security, "SecTaskCopyValueForEntitlement");
    id value = nil;
    if (createTask && copyValue) {
        void *task = createTask(kCFAllocatorDefault);
        if (task) {
            CFTypeRef raw = copyValue(task, (__bridge CFStringRef)key, NULL);
            value = CFBridgingRelease(raw);
            CFRelease(task);
        }
    }
    dlclose(security);
    return value;
}

NSArray<NSString *> *WCEntitledAppGroups(void) {
    id value = WCCopyEntitlement(@"com.apple.security.application-groups");
    NSMutableArray<NSString *> *groups = [NSMutableArray array];
    if ([value isKindOfClass:NSString.class]) [groups addObject:value];
    if ([value isKindOfClass:NSArray.class]) {
        for (id item in value) {
            if ([item isKindOfClass:NSString.class]) [groups addObject:item];
        }
    }
    return groups;
}

NSString *WCResolvedAppGroup(void) {
    static NSString *resolved;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableArray<NSString *> *ordered = [NSMutableArray array];
        NSArray<NSString *> *entitled = WCEntitledAppGroups();
        // 优先本工程自己的组（签名工具可能改名），其次任意可用组。
        for (NSString *g in entitled) {
            if ([g rangeOfString:@"wcduoglass" options:NSCaseInsensitiveSearch].location != NSNotFound) {
                [ordered addObject:g];
            }
        }
        for (NSString *g in entitled) {
            if (![ordered containsObject:g]) [ordered addObject:g];
        }
        if (![ordered containsObject:kDefaultGroup]) [ordered addObject:kDefaultGroup];
        NSFileManager *files = NSFileManager.defaultManager;
        for (NSString *g in ordered) {
            if ([files containerURLForSecurityApplicationGroupIdentifier:g]) {
                resolved = g;
                break;
            }
        }
    });
    return resolved;
}

#pragma mark - Grant

static NSString *WCSystemBuildString(void) {
    char build[64] = {0};
    size_t length = sizeof(build) - 1;
    if (sysctlbyname("kern.osversion", build, &length, NULL, 0) != 0 || !build[0]) return nil;
    return [NSString stringWithUTF8String:build];
}

// 与 WQ Files 的 WQWorseQueryPatchedBuild 相同：iOS 27.3 beta 2（24C5049d）起
// Apple 修补了 worse_query；24C 这一代里只保留 beta 2 之前的构建。
static BOOL WCWorseQueryPatchedBuild(NSString *build) {
    const char *s = build.UTF8String;
    if (!s) return NO;
    int major = 0, number = 0, digits = 0;
    while (*s >= '0' && *s <= '9') { major = major * 10 + (*s++ - '0'); digits++; }
    if (!digits || *s < 'A' || *s > 'Z') return NO;
    char train = *s++;
    digits = 0;
    while (*s >= '0' && *s <= '9' && digits < 6) { number = number * 10 + (*s++ - '0'); digits++; }
    if (!digits) return NO;
    if (major != 24) return major > 24;
    if (train != 'C') return train > 'C';
    return !(number >= 5000 && number < 5049);
}

static void WCSystemVersionState(BOOL *hasWorseQueryOS, BOOL *patched) {
    static BOOL cachedHasOS, cachedPatched;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cachedHasOS = NSProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26;
        NSString *build = WCSystemBuildString();
        cachedPatched = cachedHasOS && build.length && WCWorseQueryPatchedBuild(build);
    });
    if (hasWorseQueryOS) *hasWorseQueryOS = cachedHasOS;
    if (patched) *patched = cachedPatched;
}

BOOL WCWorseQueryOSSupported(void) {
    BOOL hasOS = NO, patched = NO;
    WCSystemVersionState(&hasOS, &patched);
    return hasOS && !patched;
}

BOOL WCWorseQueryAvailable(void) {
    return WCWorseQueryOSSupported() && WCResolvedAppGroup() != nil;
}

static NSString *WCRouteLabel(WCSandboxRoute route) {
    if (route == WCSandboxRoutePreferHotdog) return @"prefer hotd0g";
    if (route == WCSandboxRouteWorseQueryOnly) return @"worse_query only";
    return @"automatic";
}

WCSandboxRoute WCSandboxAccessRoute(void) {
    NSInteger value = [NSUserDefaults.standardUserDefaults integerForKey:kSandboxRoutePreference];
    if (value < WCSandboxRouteAutomatic || value > WCSandboxRouteWorseQueryOnly) return WCSandboxRouteAutomatic;
    return (WCSandboxRoute)value;
}

// worse_query 不可用时（没有 App Group 或系统已修补），“仅 worse_query”
// 不能把唯一可用的 hotd0g 也关掉；设置页会把这种情况显示成自动。
static WCSandboxRoute WCEffectiveSandboxRoute(void) {
    return WCEffectiveSandboxRouteForAvailability(WCSandboxAccessRoute(), WCWorseQueryAvailable());
}

void WCSetSandboxAccessRoute(WCSandboxRoute route) {
    if (route < WCSandboxRouteAutomatic || route > WCSandboxRouteWorseQueryOnly) return;
    BOOL changed = route != WCSandboxAccessRoute();
    [NSUserDefaults.standardUserDefaults setInteger:route forKey:kSandboxRoutePreference];
    WCSandboxLog(@"access route set to %@", WCRouteLabel(route));
    if (changed) wq_hotdog_reset();
}

static NSString *WCDescribeWorseQuery(int64_t code) {
    switch (code) {
        case -1: return @"consume failed";
        case -2: return @"API missing";
        case -3: return @"query create failed";
        case -4: return @"symlink failed";
        case -5: return @"query rejected";
        case -6: return @"no token";
        case -8: return @"token does not open target";
        case -255: return @"target missing";
        default: return [NSString stringWithFormat:@"%lld", code];
    }
}

static NSString *WCDescribeHotdog(int64_t code) {
    switch (code) {
        case -1: return @"unsupported path";
        case -2: return @"Shortcuts XPC unavailable";
        case -3: return @"target inode unknown";
        case -4: return @"no token or carrier denied";
        case -5: return @"token did not open target";
        default: return [NSString stringWithFormat:@"%lld", code];
    }
}

static void WCReleaseSandboxHandle(int64_t handle) {
    if (handle < 0) return;
    typedef int (*release_fn)(int64_t);
    static release_fn releaseExtension;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ releaseExtension = (release_fn)dlsym(RTLD_DEFAULT, "sandbox_extension_release"); });
    if (releaseExtension) releaseExtension(handle);
    else worse_query_release(handle);
}

// token 是否真正覆盖目标由请求本身验证；只有沙盒拒绝（EPERM）表示未生效，
// EACCES 等属于普通文件权限，不能因此把有效 handle 丢掉。
static BOOL WCProbeOpen(NSString *path) {
    int saved = errno;
    int fd = open(path.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
    int error = errno;
    if (fd >= 0) close(fd);
    errno = saved;
    return fd >= 0 || error != EPERM;
}

static int64_t WCWorseQueryGrant(NSString *path, NSString *group, NSString **detail) {
    NSMutableArray<NSString *> *attempts = [NSMutableArray array];
    for (int pass = 0; pass < 2; ++pass) {
        BOOL alt = (pass == 1);
        int64_t handle = worse_query(path, group, alt, false);
        if (handle >= 0) {
            if (WCProbeOpen(path)) {
                if (detail) *detail = alt ? @"worse_query (alt flags)" : @"worse_query (std flags)";
                return handle;
            }
            WCReleaseSandboxHandle(handle);
            handle = -8;
        }
        [attempts addObject:[NSString stringWithFormat:@"worse_query %@: %@", alt ? @"alt" : @"std",
                             WCDescribeWorseQuery(handle)]];
        if (handle == -2) break;
    }
    if (detail) *detail = [attempts componentsJoinedByString:@"; "];
    return -1;
}

static int64_t WCHotdogGrant(NSString *path, NSString **detail) {
    NSString *before = wq_hotdog_status();
    int64_t handle = wq_hotdog_token(path);
    if (handle >= 0) {
        if (WCProbeOpen(path)) {
            if (detail) *detail = [NSString stringWithFormat:@"hotd0g (%@)", wq_hotdog_status()];
            return handle;
        }
        WCReleaseSandboxHandle(handle);
        if (detail) *detail = @"hotd0g: token did not open target";
        return -1;
    }
    if (detail) {
        NSString *status = wq_hotdog_status();
        *detail = [NSString stringWithFormat:@"hotd0g: %@ (%@; %@)", WCDescribeHotdog(handle),
                   status.length ? status : before, before.length ? before : @"not probed"];
    }
    return -1;
}

int64_t WCGrantAccess(NSString *path, NSString **method) {
    if (!path.length) {
        if (method) *method = @"empty path";
        return -1;
    }
    WCSandboxRoute route = WCEffectiveSandboxRoute();
    BOOL worseQueryAvailable = WCWorseQueryAvailable();
    NSString *group = WCResolvedAppGroup();
    WCSandboxGrantPlan plan = WCSandboxPlanGrant(route, worseQueryAvailable);
    NSMutableArray<NSString *> *attempts = [NSMutableArray array];
    // hotd0g 签名不认已锁定时直接跳过它：worse_query 优先照常走，
    // 不再每次授权都去撞 XPC 刷日志，也不阻塞其它功能。
    NSString *identityProblem = wq_hotdog_identity_problem();
    if (identityProblem.length) {
        plan.hotdogEnabled = NO;
        plan.hotdogFirst = NO;
        plan.hotdogFallback = NO;
        [attempts addObject:@"hotd0g 已标记不可用（签名不认，本次运行不再重试；重签请保持当前 Bundle ID 与原 App Groups）"];
    }

    if (plan.hotdogFirst) {
        NSString *detail = nil;
        int64_t handle = WCHotdogGrant(path, &detail);
        if (handle >= 0) {
            if (method) *method = detail ?: @"hotd0g";
            WCSandboxLog(@"grant %@ -> %@", path, method ? *method : @"hotd0g");
            return handle;
        }
        if (detail) [attempts addObject:detail];
    }

    if (plan.worseQueryEnabled && group.length) {
        NSString *detail = nil;
        int64_t handle = WCWorseQueryGrant(path, group, &detail);
        if (handle >= 0) {
            if (method) *method = detail ?: @"worse_query";
            WCSandboxLog(@"grant %@ -> %@", path, method ? *method : @"worse_query");
            return handle;
        }
        if (detail) [attempts addObject:detail];
    } else if (route != WCSandboxRouteWorseQueryOnly) {
        BOOL hasOS = NO, patched = NO;
        WCSystemVersionState(&hasOS, &patched);
        if (!hasOS) [attempts addObject:@"worse_query unavailable (requires iOS 26+)"];
        else if (patched) [attempts addObject:@"worse_query patched on this iOS build"];
        else [attempts addObject:@"worse_query unavailable (no App Group)"];
    }

    if (plan.hotdogFallback) {
        NSString *detail = nil;
        int64_t handle = WCHotdogGrant(path, &detail);
        if (handle >= 0) {
            if (method) *method = detail ?: @"hotd0g";
            WCSandboxLog(@"grant %@ -> %@", path, method ? *method : @"hotd0g");
            return handle;
        }
        if (detail) [attempts addObject:detail];
    } else if (!plan.hotdogEnabled) {
        [attempts addObject:@"hotd0g disabled by access route"];
    }

    NSString *combined = [attempts componentsJoinedByString:@"; "];
    if (method) *method = combined.length ? combined : @"no access route available";
    // 同一路径反复失败只记一次，避免 Solarium 等入口把日志刷满。
    static NSMutableSet<NSString *> *loggedGrantFailures;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ loggedGrantFailures = [NSMutableSet set]; });
    @synchronized (loggedGrantFailures) {
        if (![loggedGrantFailures containsObject:path]) {
            [loggedGrantFailures addObject:path];
            WCSandboxLog(@"grant failed for %@: %@", path, method ? *method : combined);
        }
    }
    return -1;
}

void WCReleaseAccess(int64_t handle) {
    WCReleaseSandboxHandle(handle);
}

NSDictionary<NSString *, id> *WCSandboxEnvironment(void) {
    BOOL hasOS = NO, patched = NO;
    WCSystemVersionState(&hasOS, &patched);
    NSArray<NSString *> *groups = WCEntitledAppGroups();
    NSString *group = WCResolvedAppGroup();
    BOOL worseQueryAvailable = hasOS && !patched && group.length;
    WCSandboxRoute preference = WCSandboxAccessRoute();
    WCSandboxRoute effective = WCEffectiveSandboxRoute();
    WCSandboxGrantPlan plan = WCSandboxPlanGrant(effective, worseQueryAvailable);
    BOOL hotdogAllowed = plan.hotdogEnabled;
    BOOL carrierReady = wq_hotdog_has_carrier();
    NSString *hotdogStatus = wq_hotdog_status() ?: @"not probed yet";
    NSString *bundleID = NSBundle.mainBundle.bundleIdentifier ?: @"";
    NSString *signingBundleID = wq_hotdog_signing_bundle_id() ?: @"";
    return @{
        @"groups": groups ?: @[],
        @"appGroup": group ?: @"",
        @"ready": @(worseQueryAvailable || hotdogAllowed),
        @"system": NSProcessInfo.processInfo.operatingSystemVersionString ?: @"unknown",
        @"build": WCSystemBuildString() ?: @"unknown",
        @"worseQueryOSSupported": @(hasOS && !patched),
        @"worseQueryPatched": @(hasOS && patched),
        @"worseQueryAvailable": @(worseQueryAvailable),
        @"route": @(effective),
        @"routePreference": @(preference),
        @"routeLabel": WCRouteLabel(effective),
        @"hotdogAllowed": @(hotdogAllowed),
        @"hotdogCarrier": @(carrierReady),
        @"hotdogStatus": hotdogStatus,
        @"hotdogIdentityProblem": wq_hotdog_identity_problem() ?: @"",
        @"bundleID": bundleID,
        @"signingBundleID": signingBundleID,
        @"applicationIdentifier": wq_hotdog_application_identifier() ?: @"",
        // 唯一定义见 WCSandbox.h WCIsCloneBundleID：Bundle ID 与签名 ID
        // 不一致才算，不再拿原包 ID 硬编码比。
        @"isClone": @(WCIsCloneBundleID(bundleID, signingBundleID)),
    };
}

BOOL WCSetHotdogCarrierURL(NSURL *url) {
    if (!url) return NO;
    BOOL saved = wq_hotdog_set_carrier_url(url);
    WCSandboxLog(@"hotdog carrier %@ (%@)", saved ? @"saved" : @"rejected", url.lastPathComponent ?: @"picked item");
    return saved;
}

NSDictionary<NSString *, id> *WCTestHotdogAccess(void) {
    NSString *probe = @"/private/var/mobile/Containers/Data/Application";
    WCSandboxLog(@"hotdog self-test: listing %@", probe);
    NSArray<NSString *> *items = wq_hotdog_list_dir(probe);
    NSString *status = wq_hotdog_status() ?: @"unknown";
    BOOL ok = items != nil;
    WCSandboxLog(@"hotdog self-test %@: %@ (%@)", ok ? @"passed" : @"failed",
                 ok ? [NSString stringWithFormat:@"%lu entries", (unsigned long)items.count] : @"no listing", status);
    return @{@"ok": @(ok), @"count": @(items.count), @"status": status};
}

#pragma mark - 微信容器定位

typedef void *(*q_create_fn)(void);
typedef void (*q_set_class_fn)(void *, uint64_t);
typedef void (*q_set_identifiers_fn)(void *, xpc_object_t);
typedef void (*q_set_flags_fn)(void *, uint64_t);
typedef void *(*q_get_one_fn)(void *);
typedef const char *(*q_obj_path_fn)(void *);
typedef void (*q_free_fn)(void *);

/// 用 fsgetpath 做 inode 反查，扫描出微信数据容器的 UUID。
///
/// APFS 的 inode 大致按创建顺序分配，微信的偏好设置 plist 和 mmexpt 缓存文件都是
/// 近期写过的，所以从当前 inode 高水位向下扫，很快就能撞到带 com.tencent.xin 的路径。
static NSString *WCInodeScanWeChatContainer(NSString *bundleIdentifier, NSMutableString *log) {
    struct statfs volume;
    if (statfs(NSHomeDirectory().fileSystemRepresentation, &volume) != 0) {
        [log appendString:GLText(@"inode 扫描：statfs 失败\n")];
        return nil;
    }
    // 新建一个临时文件拿到当前 inode 高水位。
    uint64_t top = 0;
    NSString *probe = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    int fd = open(probe.fileSystemRepresentation, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0600);
    if (fd >= 0) {
        struct stat st;
        if (fstat(fd, &st) == 0) top = st.st_ino;
        close(fd);
        unlink(probe.fileSystemRepresentation);
    }
    const uint64_t margin = 262144, fallbackTop = 40000000;
    uint64_t start = top ? top + margin : fallbackTop;

    char path[PATH_MAX];
    NSTimeInterval began = NSProcessInfo.processInfo.systemUptime;
    uint64_t scanned = 0, hits = 0;
    NSString *found = nil;

    for (uint64_t inode = start; inode >= 16; --inode) {
        if ((inode & 4095) == 0 && NSProcessInfo.processInfo.systemUptime - began > 25.0) break;
        scanned++;
        if (fsgetpath(path, sizeof(path), &volume.f_fsid, inode) <= 0) continue;
        if (!strstr(path, "Containers/Data/Application/")) continue;
        if (!strstr(path, bundleIdentifier.UTF8String)) continue;
        NSString *full = [NSString stringWithUTF8String:path];
        if (!full.length) continue;
        NSString *container = GlassContainerFromPreferencePath(full, bundleIdentifier, NSHomeDirectory());
        if (!container.length) continue;
        hits++;
        [log appendFormat:GLText(@"inode %llu → %@\n  容器：%@\n"), inode, full, container];
        found = container;
        break;
    }
    [log appendFormat:GLText(@"inode 扫描：从 %llu 向下扫 %llu 个 inode，命中目标路径 %llu 个，用时 %.2fs%@\n"),
     start, scanned, hits, NSProcessInfo.processInfo.systemUptime - began,
     found ? @"" : GLText(@"（未找到）")];
    return found;
}

static NSString *WCNormalizedContainerPath(NSString *path) {
    NSString *root = GlassCanonicalDataContainer(path);
    NSString *own = GlassCanonicalDataContainer(NSHomeDirectory());
    return root && ![root isEqual:own] ? root : nil;
}

NSString *GlassDataContainerForBundleIdentifier(NSString *bundleIdentifier, NSString **diagnostic) {
    if (!bundleIdentifier.length) return nil;
    NSMutableString *log = [NSMutableString string];
    // 方法 1：LaunchServices 的 LSApplicationProxy。container class 的编号在不同 iOS 版本
    // 上不保证一致，靠猜不可靠，优先用这个。
    dlopen("/System/Library/Frameworks/CoreServices.framework/CoreServices", RTLD_LAZY | RTLD_LOCAL);
    Class proxy = NSClassFromString(@"LSApplicationProxy");
    SEL proxySel = NSSelectorFromString(@"applicationProxyForIdentifier:");
    if (proxy && [proxy respondsToSelector:proxySel]) {
        id appProxy = ((id (*)(id, SEL, NSString *))objc_msgSend)(proxy, proxySel, bundleIdentifier);
        if (appProxy) {
            for (NSString *key in @[@"dataContainerURL", @"containerURL", @"bundleURL"]) {
                SEL getter = NSSelectorFromString(key);
                if (![appProxy respondsToSelector:getter]) {
                    [log appendFormat:GLText(@"LSApplicationProxy 无 %@ 属性\n"), key];
                    continue;
                }
                id value = ((id (*)(id, SEL))objc_msgSend)(appProxy, getter);
                NSString *path = [value isKindOfClass:NSURL.class] ? ((NSURL *)value).path : nil;
                [log appendFormat:@"LSApplicationProxy.%@ = %@\n", key, path ?: @"(nil)"];
                NSString *containerPath = WCNormalizedContainerPath(path);
                if (containerPath.length) {
                    if (diagnostic) *diagnostic = log;
                    return containerPath;
                }
            }
        } else {
            [log appendString:GLText(@"LSApplicationProxy 返回 nil —— 目标应用可能没有安装\n")];
        }
    } else {
        [log appendString:GLText(@"LSApplicationProxy 不可用\n")];
    }

    // 方法 1b：LaunchServices 的已安装应用列表。iOS 27.3 等版本即使单应用
    // 代理取不到容器，工作区接口仍能提供 dataContainerURL。
    Class workspaceClass = NSClassFromString(@"LSApplicationWorkspace");
    SEL defaultWorkspaceSel = NSSelectorFromString(@"defaultWorkspace");
    SEL allAppsSel = NSSelectorFromString(@"allInstalledApplications");
    if (workspaceClass && [workspaceClass respondsToSelector:defaultWorkspaceSel]) {
        @try {
            id workspace = ((id (*)(id, SEL))objc_msgSend)(workspaceClass, defaultWorkspaceSel);
            if (workspace && [workspace respondsToSelector:allAppsSel]) {
                id apps = ((id (*)(id, SEL))objc_msgSend)(workspace, allAppsSel);
                SEL idSel = NSSelectorFromString(@"bundleIdentifier");
                SEL containerSel = NSSelectorFromString(@"dataContainerURL");
                for (id app in [apps isKindOfClass:NSArray.class] ? apps : @[]) {
                    if (![app respondsToSelector:idSel] || ![app respondsToSelector:containerSel]) continue;
                    id appID = ((id (*)(id, SEL))objc_msgSend)(app, idSel);
                    if (![appID isKindOfClass:NSString.class] || ![appID isEqualToString:bundleIdentifier]) continue;
                    id value = ((id (*)(id, SEL))objc_msgSend)(app, containerSel);
                    NSString *path = [value isKindOfClass:NSURL.class] ? ((NSURL *)value).path : nil;
                    NSString *containerPath = WCNormalizedContainerPath(path);
                    [log appendFormat:@"LSApplicationWorkspace.dataContainerURL = %@\n", path ?: @"(nil)"];
                    if (containerPath.length) {
                        if (diagnostic) *diagnostic = log;
                        return containerPath;
                    }
                    break;
                }
                [log appendString:GLText(@"LSApplicationWorkspace 未命中目标数据容器\n")];
            } else {
                [log appendString:GLText(@"LSApplicationWorkspace 无应用列表\n")];
            }
        } @catch (NSException *exception) {
            [log appendFormat:GLText(@"LSApplicationWorkspace 异常：%@\n"), exception.reason ?: exception.name];
        }
    } else {
        [log appendString:GLText(@"LSApplicationWorkspace 不可用\n")];
    }

    // 方法 2：container_query 逐个 class 探测（兜底）。
    NSString *found = nil;
    void *mgr = dlopen("/usr/lib/system/libsystem_containermanager.dylib", RTLD_NOW | RTLD_LOCAL);
    if (!mgr) {
        [log appendString:GLText(@"dlopen libsystem_containermanager 失败\n")];
    } else {
        q_create_fn create = (q_create_fn)dlsym(mgr, "container_query_create");
        q_set_class_fn setClass = (q_set_class_fn)dlsym(mgr, "container_query_set_class");
        q_set_identifiers_fn setIdentifiers = (q_set_identifiers_fn)dlsym(mgr, "container_query_set_identifiers");
        q_set_flags_fn setFlags = (q_set_flags_fn)dlsym(mgr, "container_query_operation_set_flags");
        q_get_one_fn getOne = (q_get_one_fn)dlsym(mgr, "container_query_get_single_result");
        q_obj_path_fn getPath = (q_obj_path_fn)dlsym(mgr, "container_object_get_path");
        q_free_fn freeQuery = (q_free_fn)dlsym(mgr, "container_query_free");
        if (!create || !setClass || !setIdentifiers || !setFlags || !getOne || !getPath || !freeQuery) {
            [log appendString:GLText(@"container_query 符号缺失\n")];
        } else {
            for (uint64_t cls = 0; cls <= 32 && !found; ++cls) {
                void *q = create();
                if (!q) continue;
                setClass(q, cls);
                setIdentifiers(q, xpc_string_create(bundleIdentifier.UTF8String));
                setFlags(q, 0x100000000ULL); // metadata only，绝不创建
                void *obj = getOne(q);
                const char *raw = obj ? getPath(obj) : NULL;
                NSString *path = raw ? [NSString stringWithUTF8String:raw] : nil;
                freeQuery(q);
                if (!path.length) continue;
                [log appendFormat:@"container_query class %llu → %@\n", cls, path];
                found = WCNormalizedContainerPath(path);
            }
        }
        dlclose(mgr);
    }
    if (!found) [log appendString:GLText(@"container_query 未命中，改用 inode 反查\n")];
    if (diagnostic) *diagnostic = log;
    if (found) return found;

    // 方法 3：inode 反查（ForceDuoApp 也用这招找 csstore）。
    NSString *scanned = WCInodeScanWeChatContainer(bundleIdentifier, log);
    if (diagnostic) *diagnostic = log;
    return scanned;
}

NSString *WCWeChatDataContainer(NSString **diagnostic) {
    return GlassDataContainerForBundleIdentifier(@"com.tencent.xin", diagnostic);
}

#pragma mark - 递归查找 mmexpt

/// 递归遍历的状态。微信容器可能有几十 GB、几十万条目，所以要有预算和超时。
typedef struct {
    NSMutableArray<NSString *> *exptDirs;   ///< 名为 mmexpt 的目录（真正的目标）
    NSMutableArray<NSString *> *exptish;    ///< 名字里带 expt 的其它条目（诊断用）
    NSMutableString *tree;                  ///< 浅层结构文本（诊断用）
    NSUInteger treeLines;                   ///< 已写入 tree 的行数
    NSUInteger budget;                      ///< 还能访问多少个目录项
    NSUInteger visited;                     ///< 已访问的目录项
    NSUInteger dirs;                        ///< 已进入的目录数
    NSUInteger openFailed;                  ///< opendir 失败次数
    NSUInteger depthLimited;                ///< 因深度上限而没继续下钻的目录数
    NSTimeInterval deadline;                ///< 绝对超时点（systemUptime）
    BOOL timedOut;
    BOOL budgetHit;
} WCTreeScan;

static const NSUInteger kTreeLineLimit = 400;
static const int kMaxDepth = 8;

static BOOL WCNameHasExpt(NSString *name) {
    return [name rangeOfString:@"expt" options:NSCaseInsensitiveSearch].location != NSNotFound;
}

static void WCScanTree(WCTreeScan *s, NSString *dir, int depth) {
    if (s->timedOut || s->budgetHit) return;
    if (depth > kMaxDepth) { s->depthLimited++; return; }

    DIR *d = opendir(dir.fileSystemRepresentation);
    if (!d) {
        s->openFailed++;
        if (depth <= 1) {
            [s->tree appendFormat:GLText(@"%@⚠️ opendir 失败 errno=%d (%s)\n"),
             [@"" stringByPaddingToLength:depth * 2 withString:@" " startingAtIndex:0],
             errno, strerror(errno)];
        }
        return;
    }
    s->dirs++;

    struct dirent *entry;
    while ((entry = readdir(d)) != NULL) {
        if (s->timedOut || s->budgetHit) break;
        const char *raw = entry->d_name;
        if (raw[0] == '.' && (raw[1] == '\0' || (raw[1] == '.' && raw[2] == '\0'))) continue;

        if (s->budget == 0) { s->budgetHit = YES; break; }
        s->budget--;
        s->visited++;
        if ((s->visited & 2047) == 0 &&
            NSProcessInfo.processInfo.systemUptime > s->deadline) {
            s->timedOut = YES;
            break;
        }

        NSString *name = [NSString stringWithUTF8String:raw];
        if (!name.length) continue;
        NSString *full = [dir stringByAppendingPathComponent:name];

        // d_type 在 APFS 上可用；DT_UNKNOWN 时退回 lstat。
        BOOL isDir = NO, isLink = NO;
        if (entry->d_type == DT_DIR) {
            isDir = YES;
        } else if (entry->d_type == DT_LNK) {
            isLink = YES;
        } else if (entry->d_type == DT_UNKNOWN) {
            struct stat st;
            if (lstat(full.fileSystemRepresentation, &st) == 0) {
                isDir = S_ISDIR(st.st_mode);
                isLink = S_ISLNK(st.st_mode);
            }
        }

        if (isDir && [name isEqualToString:@"mmexpt"]) {
            [s->exptDirs addObject:full];
            [s->tree appendFormat:GLText(@"%@★ %@  ← 实验目录\n"),
             [@"" stringByPaddingToLength:depth * 2 withString:@" " startingAtIndex:0], name];
            s->treeLines++;
            continue; // 目标已找到，不再往下钻
        }

        if (WCNameHasExpt(name)) {
            [s->exptish addObject:full];
            if (s->exptish.count > 200) [s->exptish removeObjectAtIndex:0];
        }

        if (depth <= 2 && s->treeLines < kTreeLineLimit) {
            [s->tree appendFormat:@"%@%@%@\n",
             [@"" stringByPaddingToLength:depth * 2 withString:@" " startingAtIndex:0],
             name, isDir ? @"/" : (isLink ? @" →" : @"")];
            s->treeLines++;
        }

        if (isDir && !isLink) WCScanTree(s, full, depth + 1);
    }
    closedir(d);
}

NSArray<NSString *> *WCExptDirectories(NSString **diagnostic) {
    NSMutableString *log = [NSMutableString string];
    NSString *container = WCWeChatDataContainer(&log);
    if (!container) {
        if (diagnostic) *diagnostic = log;
        return @[];
    }

    // 对容器根申请扩展：实测 std flags 可以签发，扩展覆盖整棵子树，
    // 所以不需要再猜 mmexpt 到底在 Caches 还是 Documents、几层嵌套。
    NSString *method = nil;
    int64_t token = WCGrantAccess(container, &method);
    [log appendFormat:GLText(@"授权容器根 %@\n  → %@\n"), container, method ?: @"(nil)"];
    if (token < 0) {
        if (diagnostic) *diagnostic = log;
        return @[];
    }

    WCTreeScan scan;
    scan.exptDirs = [NSMutableArray array];
    scan.exptish = [NSMutableArray array];
    scan.tree = [NSMutableString string];
    scan.treeLines = 0;
    scan.budget = 600000;
    scan.visited = 0;
    scan.dirs = 0;
    scan.openFailed = 0;
    scan.depthLimited = 0;
    scan.timedOut = NO;
    scan.budgetHit = NO;
    NSTimeInterval began = NSProcessInfo.processInfo.systemUptime;
    scan.deadline = began + 40.0;

    WCScanTree(&scan, container, 0);

    [log appendString:GLText(@"\n── 容器结构（深度 ≤ 2，最多 400 行）──\n")];
    [log appendString:scan.tree];
    if (scan.treeLines >= kTreeLineLimit) [log appendString:GLText(@"…（结构输出已达上限）\n")];

    [log appendFormat:GLText(@"\n── 遍历统计 ──\n"
                       @"访问条目 %lu，进入目录 %lu，opendir 失败 %lu，"
                       @"因深度上限未下钻 %lu\n用时 %.2fs%@%@\n"),
     (unsigned long)scan.visited, (unsigned long)scan.dirs,
     (unsigned long)scan.openFailed, (unsigned long)scan.depthLimited,
     NSProcessInfo.processInfo.systemUptime - began,
     scan.timedOut ? GLText(@"（超时中止，结果可能不完整）") : @"",
     scan.budgetHit ? GLText(@"（条目预算用尽，结果可能不完整）") : @""];

    if (scan.exptish.count) {
        [log appendFormat:GLText(@"\n── 名字带 expt 的条目（%lu 个，最多列 40）──\n"),
         (unsigned long)scan.exptish.count];
        NSUInteger shown = 0;
        for (NSString *path in scan.exptish) {
            if (shown++ >= 40) break;
            [log appendFormat:@"  %@\n", path];
        }
    }

    NSArray<NSString *> *result = [scan.exptDirs sortedArrayUsingSelector:@selector(compare:)];
    if (result.count) {
        [log appendFormat:GLText(@"\n── 命中 mmexpt（%lu 个）──\n"), (unsigned long)result.count];
        for (NSString *path in result) [log appendFormat:@"  %@\n", path];
    } else {
        [log appendString:GLText(@"\n整棵容器树里没有名为 mmexpt 的目录。\n")];
        if (scan.exptish.count) {
            [log appendString:GLText(@"但存在名字带 expt 的条目（见上），实验数据可能换了目录名。\n")];
        } else {
            [log appendString:GLText(@"也没有任何名字带 expt 的条目：微信可能还没落盘实验缓存，"
                               @"或该账号的实验数据在别的位置。\n")];
        }
    }

    WCReleaseAccess(token);
    if (diagnostic) *diagnostic = log;
    return result;
}
