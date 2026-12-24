#import <Foundation/Foundation.h>

// 只接受数据容器根目录，拒绝容器内的备份、缓存等子目录。
static inline NSString *GlassCanonicalDataContainer(NSString *path) {
    if (![path isKindOfClass:NSString.class] || !path.length || [path.pathComponents containsObject:@".."] ||
        [path.pathComponents containsObject:@"."]) return nil;
    NSString *value = path.stringByStandardizingPath;
    if ([value hasPrefix:@"/var/"]) value = [@"/private" stringByAppendingString:value];
    for (NSString *prefix in @[@"/private/var/mobile/Containers/Data/Application/", @"/private/var/containers/Data/Application/"]) {
        if (![value hasPrefix:prefix]) continue;
        NSString *suffix = [value substringFromIndex:prefix.length];
        if ([[NSUUID alloc] initWithUUIDString:suffix]) return value;
    }
    return nil;
}

// inode 证据必须是目标应用的标准偏好文件，目录或文件名包含 Bundle ID 均不算命中。
static inline NSString *GlassContainerFromPreferencePath(NSString *path, NSString *bundleIdentifier, NSString *ownContainer) {
    if (![bundleIdentifier isKindOfClass:NSString.class] || !bundleIdentifier.length ||
        [bundleIdentifier containsString:@"/"] || [path.pathComponents containsObject:@".."] ||
        [path.pathComponents containsObject:@"."]) return nil;
    NSString *full = path.stringByStandardizingPath;
    if (![full.lastPathComponent isEqual:[bundleIdentifier stringByAppendingString:@".plist"]]) return nil;
    NSString *preferences = full.stringByDeletingLastPathComponent;
    NSString *library = preferences.stringByDeletingLastPathComponent;
    if (![preferences.lastPathComponent isEqual:@"Preferences"] || ![library.lastPathComponent isEqual:@"Library"]) return nil;
    NSString *root = GlassCanonicalDataContainer(library.stringByDeletingLastPathComponent);
    NSString *own = GlassCanonicalDataContainer(ownContainer);
    if (!root || (own && [root isEqual:own])) return nil;
    return root;
}
