#import "GlassLocalization.h"
#import "WeiboGlassStore.h"
#import "Upstream/WCSandbox.h"
#import <CommonCrypto/CommonDigest.h>
#import <sys/stat.h>
#import <TargetConditionals.h>

static NSString *const WBPrefs=@"Library/Preferences";
static NSString *const WBGlobal=@"WBAB2GlobalConfiguration.plist";
static NSString *const WBMain=@"com.sina.weibo.plist";
static NSString *const WBABKey=@"WBAB2ServerABDictionaryConfiguration";
static NSString *const WBAlchemy=@"com.mobileconfig.alchemy.session-user-";
static NSString *const WBPrimary=@"p_current_liquidGlass_tab_enable";
// 反向键来自 zhosix/LiquidGlassHelper（GPL-3.0）Sources/Weibo.swift：开启时写 false。
static NSString *const WBDisable=@"feature_use_liquidGlass_tab_disable";

static NSArray<NSString *> *WBKeys(void) {
    return @[WBPrimary,WBDisable,@"p_feed_detail_dyna_bottom_bar_glass_search_enable",@"p_enable_feed_detail_glass_height"];
}
static NSDictionary *WBFailure(NSString *message) { return @{@"ok":@NO,@"message":message?:GLText(@"微博操作失败")}; }
static NSString *WBIdentity(NSString *root) { return [root hasPrefix:@"/private/var/"]?[root substringFromIndex:8]:root; }
static NSString *WBNormalize(NSString *root) {
    if(!root.length)return nil;
    if([root hasSuffix:@"/"])root=[root substringToIndex:root.length-1];
#if WB_GLASS_TESTING
    if([root isEqual:NSProcessInfo.processInfo.environment[@"WB_GLASS_FIXTURE"]])return root;
#endif
    for(NSString *prefix in @[@"/private/var/mobile/Containers/Data/Application/",@"/var/mobile/Containers/Data/Application/"]) {
        if(![root hasPrefix:prefix])continue;
        NSString *uuid=[root substringFromIndex:prefix.length];
        if(uuid.length==36 && [[NSUUID alloc] initWithUUIDString:uuid])return root;
    }
    return nil;
}
static BOOL WBSafePath(NSString *root,NSString *path) {
    if(![path hasPrefix:[root stringByAppendingString:@"/"]])return NO;
    NSString *cursor=root;struct stat st;
    if(lstat(root.fileSystemRepresentation,&st)||!S_ISDIR(st.st_mode))return NO;
    for(NSString *part in [[path substringFromIndex:root.length+1] pathComponents]) {
        cursor=[cursor stringByAppendingPathComponent:part];
        if(lstat(cursor.fileSystemRepresentation,&st)||S_ISLNK(st.st_mode))return NO;
    }
    return YES;
}
static NSData *WBRead(NSString *root,NSString *relative) {
    NSString *path=[root stringByAppendingPathComponent:relative];struct stat st;
    if(!WBSafePath(root,path)||lstat(path.fileSystemRepresentation,&st)||!S_ISREG(st.st_mode)||st.st_size<2||st.st_size>16*1024*1024)return nil;
    return [NSData dataWithContentsOfFile:path];
}
static NSMutableDictionary *WBDecode(NSData *data,NSPropertyListFormat *format) {
    id value=data?[NSPropertyListSerialization propertyListWithData:data options:NSPropertyListMutableContainers format:format error:NULL]:nil;
    return [value isKindOfClass:NSMutableDictionary.class]?value:nil;
}
static BOOL WBSetImmutable(NSString *path,BOOL locked) {
    struct stat st;if(lstat(path.fileSystemRepresentation,&st)||!S_ISREG(st.st_mode)||S_ISLNK(st.st_mode))return NO;
    u_int flags=locked?(st.st_flags|UF_IMMUTABLE):(st.st_flags&~UF_IMMUTABLE);
    return flags==st.st_flags||chflags(path.fileSystemRepresentation,flags)==0;
}
static BOOL WBOn(id value) {
    if([value isKindOfClass:NSString.class])return [[(NSString *)value lowercaseString] isEqual:@"true"]||[value isEqual:@"1"];
    return [value isKindOfClass:NSNumber.class]&&[value boolValue];
}
static NSArray<NSString *> *WBFiles(NSString *root) {
    NSString *directory=[root stringByAppendingPathComponent:WBPrefs];
    if(!WBSafePath(root,directory))return nil;
    NSMutableArray *files=[NSMutableArray arrayWithObject:[WBPrefs stringByAppendingPathComponent:WBGlobal]];
    for(NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:directory error:NULL]) {
        if(![name hasSuffix:@"_WBAB2Configuration.plist"])continue;
        NSString *uid=[name substringToIndex:name.length-@"_WBAB2Configuration.plist".length];
        NSCharacterSet *digits=[NSCharacterSet decimalDigitCharacterSet];
        if(!uid.length||[uid rangeOfCharacterFromSet:digits.invertedSet].location!=NSNotFound)continue;
        [files addObject:[WBPrefs stringByAppendingPathComponent:name]];
    }
    return files;
}
static NSString *WBVersion(NSDictionary *prefs) {
    for(NSString *key in @[@"WBInternalVersion",@"appVersion",@"clientVersion",@"wb_version"]) {
        id value=prefs[key];if([value isKindOfClass:NSString.class]&&[value length])return value;
    }
    return GLText(@"未知");
}
NSString *WeiboGlassBackupRoot(void) {
#if WB_GLASS_TESTING
    NSString *fixture=NSProcessInfo.processInfo.environment[@"WB_GLASS_BACKUP_ROOT"];if(fixture.length)return fixture;
#endif
    return [[NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES) firstObject] stringByAppendingPathComponent:@"Backups/Weibo"];
}
static NSString *WBBaseline(NSString *root) {
    NSData *data=[WBIdentity(root) dataUsingEncoding:NSUTF8StringEncoding];unsigned char hash[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes,(CC_LONG)data.length,hash);NSMutableString *name=[NSMutableString string];
    for(NSUInteger i=0;i<sizeof(hash);i++)[name appendFormat:@"%02x",hash[i]];
    return [[WeiboGlassBackupRoot() stringByAppendingPathComponent:@"OriginalSettings"] stringByAppendingPathComponent:[name stringByAppendingString:@".plist"]];
}
static BOOL WBSave(NSDictionary *record,NSString *path) {
    if(![NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL])return NO;
    NSData *data=[NSPropertyListSerialization dataWithPropertyList:record format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
    return data&&[data writeToFile:path options:NSDataWritingAtomic error:NULL];
}
static NSDictionary *WBWithRoot(NSString *container,NSDictionary *(^operation)(NSString *)) {
    NSString *root=WBNormalize(container);if(!root)return WBFailure(GLText(@"微博数据容器路径无效"));
    NSString *method=nil;int64_t token=WCGrantAccess(root,&method);
    if(token<0)return WBFailure([NSString stringWithFormat:GLText(@"未取得微博文件访问权限。请检查连接设置里的 App Groups 或 hotd0g。%@"),method.length?[@"\n" stringByAppendingString:method]:@""]);
    @try{return operation(root);}@finally{WCReleaseAccess(token);}
}
NSDictionary *WeiboGlassDiscover(void) {
    NSString *diagnostic=nil,*root=GlassDataContainerForBundleIdentifier(@"com.sina.weibo",&diagnostic);
    return @{@"ok":@(root.length>0),@"container":root?:@"",@"diagnostic":diagnostic?:@""};
}
static BOOL WBApplyAB(NSMutableDictionary *file,NSDictionary *original,BOOL enabled,BOOL restore) {
    NSMutableDictionary *dict=file[WBABKey];NSDictionary *old=original[WBABKey];
    if(![dict isKindOfClass:NSMutableDictionary.class]||(old&&![old isKindOfClass:NSDictionary.class]))return NO;
    for(NSString *key in WBKeys()) {
        if(restore){id previous=old[key];if(previous)dict[key]=previous;else [dict removeObjectForKey:key];}
        else {id current=dict[key];if(current&&![current isKindOfClass:NSString.class]&&![current isKindOfClass:NSNumber.class])return NO;dict[key]=([key isEqual:WBDisable]?!enabled:enabled)?@"true":@"false";}
    }
    return YES;
}
static void WBApplyAlchemy(NSMutableDictionary *file,NSDictionary *original,BOOL enabled,BOOL restore) {
    if(!file)return;
    for(NSString *name in file) {
        if(![name hasPrefix:WBAlchemy])continue;
        NSMutableDictionary *session=file[name];NSMutableArray *datas=[session isKindOfClass:NSMutableDictionary.class]?session[@"datas"]:nil;
        if(![datas isKindOfClass:NSMutableArray.class])continue;
        NSDictionary *oldSession=[original[name] isKindOfClass:NSDictionary.class]?original[name]:nil;
        NSArray *oldDatas=[oldSession[@"datas"] isKindOfClass:NSArray.class]?oldSession[@"datas"]:@[];
        for(NSString *key in WBKeys()) {
            NSMutableDictionary *item=nil;
            for(id entry in datas)if([entry isKindOfClass:NSMutableDictionary.class]&&[entry[@"name"] isEqual:key]){item=entry;break;}
            if(!item)continue;
            id previous=nil;BOOL existed=NO;
            for(id entry in oldDatas)if([entry isKindOfClass:NSDictionary.class]&&[entry[@"name"] isEqual:key]){previous=entry[@"values"];existed=YES;break;}
            if(restore){if(existed)item[@"values"]=previous?:@NO;}
            else item[@"values"]=@([key isEqual:WBDisable]?!enabled:enabled);
        }
    }
}
static BOOL WBWrite(NSData *data,NSString *root,NSString *relative,BOOL rollback) {
    NSString *path=[root stringByAppendingPathComponent:relative];if(!WBSafePath(root,path)||!WBSetImmutable(path,NO))return NO;
#if WB_GLASS_TESTING
    NSString *fail=NSProcessInfo.processInfo.environment[@"WB_GLASS_FAIL_WRITE_SUFFIX"];
    if(!rollback&&fail.length&&[relative hasSuffix:fail])return NO;
#endif
    NSDictionary *attributes=[NSFileManager.defaultManager attributesOfItemAtPath:path error:NULL];
    if(!attributes||![data writeToFile:path options:NSDataWritingAtomic error:NULL])return NO;
    NSMutableDictionary *kept=[NSMutableDictionary dictionary];
    if(attributes[NSFilePosixPermissions])kept[NSFilePosixPermissions]=attributes[NSFilePosixPermissions];
#if TARGET_OS_IPHONE
    if(attributes[NSFileProtectionKey])kept[NSFileProtectionKey]=attributes[NSFileProtectionKey];
#endif
    return [NSFileManager.defaultManager setAttributes:kept ofItemAtPath:path error:NULL]&&[WBRead(root,relative) isEqual:data];
}
static BOOL WBLock(NSString *root,NSArray<NSString *> *files,BOOL locked) {
    for(NSString *relative in files) {
        NSString *path=[root stringByAppendingPathComponent:relative];
        if(!WBSafePath(root,path)||!WBSetImmutable(path,locked))return NO;
    }
    return YES;
}
NSDictionary *WeiboGlassInspect(NSString *container) {
    return WBWithRoot(container,^NSDictionary *(NSString *root){
        NSArray *files=WBFiles(root);if(!files)return WBFailure(GLText(@"未找到微博实验配置，请先打开微博首页一次，再完全退出后刷新"));
        BOOL enabled=YES;
        for(NSString *relative in files) {
            NSDictionary *file=WBDecode(WBRead(root,relative),NULL);
            NSDictionary *dict=[file[WBABKey] isKindOfClass:NSDictionary.class]?file[WBABKey]:nil;
            if(!dict)return WBFailure(GLText(@"微博实验配置结构不兼容，未进行修改"));
            if(!WBOn(dict[WBPrimary])||WBOn(dict[WBDisable]))enabled=NO;
        }
        NSDictionary *main=WBDecode(WBRead(root,[WBPrefs stringByAppendingPathComponent:WBMain]),NULL);
        return @{@"ok":@YES,@"container":root,@"version":WBVersion(main),@"enabled":@(enabled),
                 @"accounts":@(files.count-1),@"canRestore":@([NSFileManager.defaultManager fileExistsAtPath:WBBaseline(root)])};
    });
}
static NSDictionary *WBChange(NSString *container,BOOL enabled,BOOL restore) {
    return WBWithRoot(container,^NSDictionary *(NSString *root){
        NSArray *ab=WBFiles(root);if(!ab)return WBFailure(GLText(@"未找到微博实验配置，请先打开微博首页一次，再完全退出后刷新"));
        NSString *mainRelative=[WBPrefs stringByAppendingPathComponent:WBMain];
        NSMutableArray *paths=[ab mutableCopy];NSData *mainRaw=WBRead(root,mainRelative);
        if(mainRaw)[paths addObject:mainRelative];
        NSMutableArray *raw=[NSMutableArray array],*files=[NSMutableArray array],*formats=[NSMutableArray array];
        for(NSString *relative in paths) {
            NSPropertyListFormat format=NSPropertyListBinaryFormat_v1_0;
            NSData *data=WBRead(root,relative);NSMutableDictionary *file=WBDecode(data,&format);
            if(!data||!file)return WBFailure(GLText(@"微博实验配置无法解析，未进行修改"));
            [raw addObject:data];[files addObject:file];[formats addObject:@(format)];
        }
        for(NSUInteger i=0;i<ab.count;i++)if(![files[i][WBABKey] isKindOfClass:NSMutableDictionary.class])return WBFailure(GLText(@"微博实验配置结构不兼容，未进行修改"));
        NSString *baselinePath=WBBaseline(root);NSDictionary *baseline=[NSDictionary dictionaryWithContentsOfFile:baselinePath];
        if(!baseline&&[NSFileManager.defaultManager fileExistsAtPath:baselinePath])return WBFailure(GLText(@"微博原始备份已损坏，未进行修改"));
        if(restore&&!baseline)return WBFailure(GLText(@"尚未保存微博原始设置"));
        if(!baseline) {
            baseline=@{@"container":WBIdentity(root),@"files":raw,@"paths":paths};
            if(!WBSave(baseline,baselinePath))return WBFailure(GLText(@"无法保存微博原始设置，已停止修改"));
        }
        NSArray *saved=baseline[@"files"],*savedPaths=baseline[@"paths"];
        if(![baseline[@"container"] isEqual:WBIdentity(root)]||![saved isKindOfClass:NSArray.class]||![savedPaths isKindOfClass:NSArray.class])return WBFailure(GLText(@"微博原始备份无效"));
        NSMutableDictionary *originals=[NSMutableDictionary dictionary];
        for(NSUInteger i=0;i<savedPaths.count&&i<saved.count;i++) {
            NSDictionary *old=WBDecode(saved[i],NULL);if(old)originals[savedPaths[i]]=old;
        }
        NSMutableArray *output=[NSMutableArray array];
        for(NSUInteger i=0;i<paths.count;i++) {
            NSData *current=[NSPropertyListSerialization dataWithPropertyList:files[i] format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
            NSDictionary *old=originals[paths[i]]?:WBDecode(current,NULL);
            if(i<ab.count){if(!WBApplyAB(files[i],old,enabled,restore))return WBFailure(GLText(@"微博实验字段类型不兼容，未进行修改"));}
            else WBApplyAlchemy(files[i],old,enabled,restore);
            NSData *data=[NSPropertyListSerialization dataWithPropertyList:files[i] format:[formats[i] integerValue] options:0 error:NULL];
            if(!data)return WBFailure(GLText(@"微博实验配置无法编码，未进行修改"));
            [output addObject:data];
        }
        NSString *history=[[WeiboGlassBackupRoot() stringByAppendingPathComponent:@"History"] stringByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingString:@".plist"]];
        if(!WBSave(@{@"container":WBIdentity(root),@"files":raw,@"paths":paths},history))return WBFailure(GLText(@"微博操作备份失败"));
        for(NSUInteger i=0;i<paths.count;i++)if(![WBRead(root,paths[i]) isEqual:raw[i]])return WBFailure(GLText(@"微博正在更新文件，请完全退出后重试"));
        for(NSUInteger i=0;i<paths.count;i++) {
            if([output[i] isEqual:raw[i]])continue;
            if(!WBWrite(output[i],root,paths[i],NO)) {
                BOOL recovered=YES;for(NSUInteger j=0;j<=i;j++)if(![WBRead(root,paths[j]) isEqual:raw[j]]&&!WBWrite(raw[j],root,paths[j],YES))recovered=NO;
                return WBFailure(recovered?GLText(@"微博写入失败，已回滚本次修改"):GLText(@"微博写入失败，请从操作备份恢复文件"));
            }
        }
        if(enabled&&!restore) {
            if(!WBLock(root,ab,YES)) {
                WBLock(root,ab,NO);
                BOOL recovered=YES;for(NSUInteger j=0;j<paths.count;j++)if(![WBRead(root,paths[j]) isEqual:raw[j]]&&!WBWrite(raw[j],root,paths[j],YES))recovered=NO;
                return WBFailure(recovered?GLText(@"微博实验文件无法锁定，已回滚本次修改"):GLText(@"微博实验文件无法锁定，请从操作备份恢复文件"));
            }
        } else if(!WBLock(root,ab,NO)) return WBFailure(GLText(@"无法解除微博实验文件锁定，请完全退出微博后重试"));
        return @{@"ok":@YES,@"message":restore?GLText(@"已恢复微博原始实验"):enabled?GLText(@"已锁定微博液态玻璃实验，请重新打开微博"):GLText(@"已关闭微博液态玻璃实验，请重新打开微博")};
    });
}
NSDictionary *WeiboGlassSetEnabled(NSString *container,BOOL enabled) { return WBChange(container,enabled,NO); }
NSDictionary *WeiboGlassRestoreOriginal(NSString *container) { return WBChange(container,NO,YES); }
