//
//  GlassPortCommon.m
//  玻璃助手 —— 移植模块公共层
//
//  文件工具移植自 VincentGan260/GlassForSlabs（GPL-3.0-or-later）
//  Sources/ObjC/ZBBackend.m（ZBReadData/ZBWriteData/ZBIsFrozen/ZBSetFrozen/
//  ZBTimestamp/ZBNorm）与 ZBStoreCommon.m（ZBWritePreserve/ZBBackupDir/
//  ZBMD5Hex/ZBSHA256Hex/ZBErrText）；仅改名 GP 前缀并去掉 slabs 的调试日志后端。
//  容器定位/授权改走基底 GlassAssistant（GPL-3.0）的 WCSandbox 接口。
//  本文件按 GPL-3.0-or-later 发布。
//

#import "GlassPortCommon.h"
#import "GlassLocalization.h"
#import "Upstream/WCSandbox.h"
#import <CommonCrypto/CommonDigest.h>
#import <sys/stat.h>
#import <fcntl.h>
#import <unistd.h>
#import <string.h>
#import <errno.h>

NSDictionary *GPResult(BOOL ok, NSString *message, NSString *log, NSDictionary *info) {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    if (info) [out addEntriesFromDictionary:info];
    out[@"ok"] = @(ok);
    out[@"message"] = message ?: @"";
    out[@"log"] = log ? [log copy] : @"";
    return out;
}

NSDictionary *GPFailure(NSString *message) {
    return @{@"ok": @NO, @"message": message ?: GLText(@"操作失败"), @"log": @""};
}

NSString *GPBackupDir(NSString *name) {
    NSString *docs = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents"];
    NSString *dir = [[docs stringByAppendingPathComponent:@"Backups"] stringByAppendingPathComponent:name];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return dir;
}

// slabs ZBBackend.m ZBNorm：统一 /var -> /private/var。
static NSString *GPNorm(NSString *path) {
    if (![path isKindOfClass:NSString.class] || path.length == 0) return @"";
    if ([path isEqualToString:@"/var"]) return @"/private/var";
    if ([path hasPrefix:@"/var/"]) return [@"/private" stringByAppendingString:path];
    return path;
}

NSData *GPReadData(NSString *path, NSError **err) {
    int fd = open(GPNorm(path).fileSystemRepresentation, O_RDONLY | O_CLOEXEC);
    if (fd < 0) {
        if (err) *err = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno
                                         userInfo:@{NSLocalizedDescriptionKey: @(strerror(errno))}];
        return nil;
    }
    struct stat st;
    if (fstat(fd, &st) != 0) { close(fd); return nil; }
    NSMutableData *data = [NSMutableData dataWithLength:(NSUInteger)MAX(st.st_size, 0)];
    uint8_t *buf = data.mutableBytes;
    NSUInteger want = data.length, got = 0;
    while (got < want) {
        ssize_t n = read(fd, buf + got, want - got);
        if (n <= 0) break;
        got += (NSUInteger)n;
    }
    close(fd);
    data.length = got;
    return data;
}

BOOL GPWriteData(NSString *path, NSData *data, NSError **err) {
    NSString *p = GPNorm(path);
    int fd = open(p.fileSystemRepresentation, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0644);
    if (fd < 0) {
        if (err) *err = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno
                                         userInfo:@{NSLocalizedDescriptionKey: @(strerror(errno))}];
        return NO;
    }
    const uint8_t *bytes = data.bytes;
    NSUInteger remaining = data.length;
    while (remaining > 0) {
        ssize_t w = write(fd, bytes, remaining);
        if (w < 0) {
            if (errno == EINTR) continue;
            close(fd);
            if (err) *err = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno
                                             userInfo:@{NSLocalizedDescriptionKey: @(strerror(errno))}];
            return NO;
        }
        bytes += w; remaining -= (NSUInteger)w;
    }
    fsync(fd);
    close(fd);
    return YES;
}

// slabs ZBStoreCommon.m ZBWritePreserve：原子写 + 保留原文件权限/属主语义。
BOOL GPWritePreserve(NSString *path, NSData *data, NSError **err) {
    NSString *p = GPNorm(path);
    struct stat st;
    BOOL had = (lstat(p.fileSystemRepresentation, &st) == 0);
    if (had && ((st.st_flags & (UF_IMMUTABLE | SF_IMMUTABLE)) || !(st.st_mode & 0222))) {
        GPSetFrozen(p, NO);
        if (lstat(p.fileSystemRepresentation, &st) != 0) return NO;
    }
    mode_t mode = had ? (st.st_mode & 0777) : 0644;
    if ((mode & 0222) == 0) mode |= 0200;
    if (had && st.st_uid != geteuid()) {
        if (GPWriteData(p, data, err)) {
            chmod(p.fileSystemRepresentation, mode);
            return YES;
        }
        return NO;
    }
    NSString *tmp = [[p stringByDeletingLastPathComponent] stringByAppendingPathComponent:
                     [NSString stringWithFormat:@".%@.gptmp", p.lastPathComponent]];
    int fd = open(tmp.fileSystemRepresentation, O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, mode);
    if (fd >= 0) {
        const uint8_t *ptr = data.bytes; NSUInteger rem = data.length; BOOL ok = YES;
        while (rem > 0) {
            ssize_t w = write(fd, ptr, rem);
            if (w < 0) { if (errno == EINTR) continue; ok = NO; break; }
            ptr += w; rem -= (NSUInteger)w;
        }
        if (ok) fsync(fd);
        close(fd);
        if (ok) chmod(tmp.fileSystemRepresentation, mode);
        if (ok && rename(tmp.fileSystemRepresentation, p.fileSystemRepresentation) == 0) return YES;
        unlink(tmp.fileSystemRepresentation);
    }
    return GPWriteData(p, data, err);
}

BOOL GPFileExists(NSString *path) {
    struct stat st;
    return lstat(GPNorm(path).fileSystemRepresentation, &st) == 0;
}

BOOL GPIsDirectory(NSString *path) {
    struct stat st;
    return stat(GPNorm(path).fileSystemRepresentation, &st) == 0 && S_ISDIR(st.st_mode);
}

BOOL GPIsFrozen(NSString *path) {
    struct stat st;
    if (lstat(GPNorm(path).fileSystemRepresentation, &st) != 0) return NO;
    return (st.st_flags & UF_IMMUTABLE) != 0 || (st.st_mode & 0222) == 0;
}

BOOL GPSetFrozen(NSString *path, BOOL frozen) {
    NSString *p = GPNorm(path);
    struct stat st;
    if (lstat(p.fileSystemRepresentation, &st) != 0) return NO;
    // 只用 UF_IMMUTABLE（slabs ZBBackend.m 同款注释）：SF_IMMUTABLE 普通 App 无法清除。
    if (frozen) {
        chmod(p.fileSystemRepresentation, st.st_mode & ~0222);
        int rc = chflags(p.fileSystemRepresentation, UF_IMMUTABLE);
        if (rc != 0) {
            int fd = open(p.fileSystemRepresentation, O_RDONLY | O_CLOEXEC);
            if (fd >= 0) { fchflags(fd, UF_IMMUTABLE); close(fd); }
        }
        lstat(p.fileSystemRepresentation, &st);
        return (st.st_flags & UF_IMMUTABLE) != 0;
    } else {
        int rc = chflags(p.fileSystemRepresentation, 0);
        if (rc != 0) {
            int fd = open(p.fileSystemRepresentation, O_RDONLY | O_CLOEXEC);
            if (fd >= 0) { fchflags(fd, 0); close(fd); }
        }
        chmod(p.fileSystemRepresentation, (st.st_mode & 0777) | 0200);
        lstat(p.fileSystemRepresentation, &st);
        return (st.st_flags & UF_IMMUTABLE) == 0 && (st.st_mode & 0222) != 0;
    }
}

NSString *GPTimestamp(void) {
    NSDateFormatter *df = [NSDateFormatter new];
    df.dateFormat = @"yyyyMMdd-HHmmss";
    df.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    return [df stringFromDate:[NSDate date]];
}

NSString *GPErrText(NSError *err) {
    if (!err) return @"";
    return err.localizedDescription ?: err.description ?: GLText(@"未知错误");
}

NSString *GPMD5Hex(NSData *data) {
    unsigned char d[CC_MD5_DIGEST_LENGTH] = {0};
    CC_MD5(data.bytes, (CC_LONG)data.length, d);
    NSMutableString *s = [NSMutableString stringWithCapacity:CC_MD5_DIGEST_LENGTH * 2];
    for (int i = 0; i < CC_MD5_DIGEST_LENGTH; i++) [s appendFormat:@"%02x", d[i]];
    return s;
}

NSString *GPSHA256Hex(NSData *data) {
    unsigned char d[CC_SHA256_DIGEST_LENGTH] = {0};
    CC_SHA256(data.bytes, (CC_LONG)data.length, d);
    NSMutableString *s = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [s appendFormat:@"%02x", d[i]];
    return s;
}

void GPLog(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    WCSandboxLog(@"%@", message);
}

NSString *GPIdentity(NSString *root) {
    return [root hasPrefix:@"/private/var/"] ? [root substringFromIndex:8] : root;
}

NSDictionary *GPDiscover(NSString *bundleIdentifier) {
    NSString *diagnostic = nil;
    NSString *root = GlassDataContainerForBundleIdentifier(bundleIdentifier, &diagnostic);
    return @{@"ok": @(root.length > 0), @"container": root ?: @"", @"diagnostic": diagnostic ?: @""};
}

// 与基底 TaobaoGlassStore.m TBNormalize/TBWithRoot 同款校验与授权。
static NSString *GPNormalizeContainer(NSString *root) {
    if (!root.length) return nil;
    root = GPNorm(root);
    if ([root hasSuffix:@"/"]) root = [root substringToIndex:root.length - 1];
    for (NSString *prefix in @[@"/private/var/mobile/Containers/Data/Application/",
                                @"/var/mobile/Containers/Data/Application/",
                                @"/private/var/containers/Data/Application/",
                                @"/var/containers/Data/Application/"]) {
        if (![root hasPrefix:prefix]) continue;
        NSString *uuid = [root substringFromIndex:prefix.length];
        if (uuid.length == 36 && [[NSUUID alloc] initWithUUIDString:uuid]) return GPNorm(root);
    }
    return nil;
}

NSDictionary *GPWithContainer(NSString *container, NSString *appName,
                              NSDictionary *(^operation)(NSString *root)) {
    NSString *root = GPNormalizeContainer(container);
    if (!root) return GPFailure([NSString stringWithFormat:GLText(@"%@数据容器路径无效"), appName]);
    NSString *method = nil;
    int64_t token = WCGrantAccess(root, &method);
    if (token < 0) {
        return GPFailure([NSString stringWithFormat:
            GLText(@"未取得%@文件访问权限。请检查连接设置里的 App Groups 或 hotd0g。%@"),
            appName, method.length ? [@"\n" stringByAppendingString:method] : @""]);
    }
    @try { return operation(root); }
    @finally { WCReleaseAccess(token); }
}
