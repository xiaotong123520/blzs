#import "GlassLocalization.h"
#import "XGlassStore.h"
#import "XFeatureArchive.h"
#import "Upstream/WCSandbox.h"
#import <CommonCrypto/CommonDigest.h>
#import <sys/stat.h>
#import <TargetConditionals.h>

static NSString *const XArchiveDirectory=@"Documents/com.twitter.TFSFeatureSwitches.config";
static NSString *const XArchivePrefix=@"app.featureswitches.4.";
static NSString *const XPreferencesRelative=@"Library/Preferences/com.atebits.Tweetie2.plist";
static NSString *const XGateKey=@"T1LiquidGlassRedesignPersistedGate";
static NSString *const XHighlightsPreferenceKey=@"LiquidGlassTabBarHighlightsEnabled";
static BOOL XPreferenceBool(id value) {return value && CFGetTypeID((__bridge CFTypeRef)value)==CFBooleanGetTypeID();}
static NSDictionary *XFailure(NSString *message) {return @{@"ok":@NO,@"message":message?:GLText(@"X 操作失败")};}
static NSString *XChild(NSString *root,NSString *relative) {return [root stringByAppendingPathComponent:relative];}
static NSString *XNormalize(NSString *path) {
    // 已存在的 /private/var 会被 Foundation 改成 /var，不能把这种别名判为非法。
    if(!path.length)return nil;
    if([path hasSuffix:@"/"])path=[path substringToIndex:path.length-1];
#if X_GLASS_TESTING
    if([path isEqual:NSProcessInfo.processInfo.environment[@"X_GLASS_FIXTURE"]])return path;
#endif
    NSString *prefix=nil;
    for(NSString *candidate in @[@"/private/var/mobile/Containers/Data/Application/",@"/var/mobile/Containers/Data/Application/"])
        if([path hasPrefix:candidate])prefix=candidate;
    if(!prefix)return nil;
    NSString *uuid=[path substringFromIndex:prefix.length];
    return uuid.length==36 && [[NSUUID alloc] initWithUUIDString:uuid]?path:nil;
}
static NSString *XIdentityRoot(NSString *root) {
    if(![root isKindOfClass:NSString.class])return nil;
    return [root hasPrefix:@"/private/var/"]?[root substringFromIndex:8]:root;
}
static BOOL XAccountValid(NSString *account) {
    if(!account.length || account.length>160 || [account isEqual:@"."] || [account isEqual:@".."])return NO;
    return [account rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.-"].invertedSet].location==NSNotFound;
}
static NSString *XAccountPath(NSString *root,NSString *account) {return XChild(root,[XArchiveDirectory stringByAppendingPathComponent:[XArchivePrefix stringByAppendingString:account]]);}
static BOOL XSafePath(NSString *root,NSString *path,NSError **error) {
    if(![path hasPrefix:[root stringByAppendingString:@"/"]])return NO;
    NSString *cursor=root;
    struct stat st;
    if(lstat(root.fileSystemRepresentation,&st) || !S_ISDIR(st.st_mode))return NO;
    for(NSString *part in [[path substringFromIndex:root.length+1] pathComponents]) {
        cursor=[cursor stringByAppendingPathComponent:part];
        if(lstat(cursor.fileSystemRepresentation,&st) || S_ISLNK(st.st_mode))return NO;
    }
    return YES;
}
static NSData *XRead(NSString *root,NSString *path,NSError **error) {
    struct stat st;
    if(!XSafePath(root,path,error) || lstat(path.fileSystemRepresentation,&st) || !S_ISREG(st.st_mode) || st.st_size<0 || st.st_size>16*1024*1024)return nil;
    return [NSData dataWithContentsOfFile:path options:0 error:error];
}
NSString *XGlassBackupRoot(void) {
#if X_GLASS_TESTING
    NSString *fixture=NSProcessInfo.processInfo.environment[@"X_GLASS_BACKUP_ROOT"];
    if(fixture.length)return fixture;
#endif
    return [[NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES) firstObject] stringByAppendingPathComponent:@"Backups/X"];
}
static NSString *XBaselineForRoot(NSString *root,NSString *account) {
    NSData *data=[[root stringByAppendingFormat:@"/%@",account] dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char hash[CC_SHA256_DIGEST_LENGTH];CC_SHA256(data.bytes,(CC_LONG)data.length,hash);
    NSMutableString *name=[NSMutableString string];for(NSUInteger i=0;i<sizeof(hash);i++)[name appendFormat:@"%02x",hash[i]];
    return [[XGlassBackupRoot() stringByAppendingPathComponent:@"OriginalSettings"] stringByAppendingPathComponent:[name stringByAppendingString:@".plist"]];
}
static NSString *XBaseline(NSString *root,NSString *account) {
    NSString *canonical=XIdentityRoot(root);
    NSString *path=XBaselineForRoot(canonical,account);
    if([NSFileManager.defaultManager fileExistsAtPath:path])return path;
    // 兼容 1.2.0 使用 /private 前缀保存的备份。
    if([canonical hasPrefix:@"/var/"]) {
        NSString *legacy=XBaselineForRoot([@"/private" stringByAppendingString:canonical],account);
        if([NSFileManager.defaultManager fileExistsAtPath:legacy])return legacy;
    }
    return path;
}
static BOOL XSaveRecord(NSDictionary *record,NSString *path,NSError **error) {
    if(![NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:error])return NO;
    NSData *data=[NSPropertyListSerialization dataWithPropertyList:record format:NSPropertyListBinaryFormat_v1_0 options:0 error:error];
    return data && [data writeToFile:path options:NSDataWritingAtomic error:error] && [[NSData dataWithContentsOfFile:path] isEqual:data];
}
static NSDictionary *XWithRoot(NSString *container,NSDictionary *(^operation)(NSString *root)) {
    NSString *root=XNormalize(container);if(!root)return XFailure(GLText(@"X 数据容器路径无效"));
    NSString *method=nil;int64_t token=WCGrantAccess(root,&method);
    if(token<0)return XFailure([NSString stringWithFormat:GLText(@"未取得 X 文件访问权限。请检查连接设置里的 App Groups 或 hotd0g。%@"),method.length?[@"\n" stringByAppendingString:method]:@""]);
    @try{return operation(root);}@finally{WCReleaseAccess(token);}
}
NSDictionary *XGlassDiscover(void) {
    NSString *diagnostic=nil,*container=GlassDataContainerForBundleIdentifier(@"com.atebits.Tweetie2",&diagnostic);
    return @{@"ok":@(container.length>0),@"container":container?:@"",@"diagnostic":diagnostic?:@""};
}
NSDictionary *XGlassInspect(NSString *container) {
    return XWithRoot(container,^NSDictionary *(NSString *root){
        NSError *error=nil;NSData *prefsData=XRead(root,XChild(root,XPreferencesRelative),&error);
        NSDictionary *prefs=prefsData?[NSPropertyListSerialization propertyListWithData:prefsData options:0 format:NULL error:&error]:nil;
        if(![prefs isKindOfClass:NSDictionary.class])return XFailure(GLText(@"X 偏好文件无法读取，请先登录并打开 X 一次"));
        NSString *directory=XChild(root,XArchiveDirectory);
        if(!XSafePath(root,directory,&error))return XFailure(GLText(@"X 账号灰度目录无法读取"));
        NSArray *files=[NSFileManager.defaultManager contentsOfDirectoryAtPath:directory error:&error];
        NSMutableArray *accounts=[NSMutableArray array];
        for(NSString *name in [files sortedArrayUsingSelector:@selector(compare:)]) {
            if(![name hasPrefix:XArchivePrefix])continue;
            NSString *account=[name substringFromIndex:XArchivePrefix.length];if(!XAccountValid(account))continue;
            NSData *data=XRead(root,XAccountPath(root,account),&error);
            NSDictionary *state=data?[XFeatureArchive stateFromData:data error:&error]:nil;
            if(state && ![state[@"account"] isEqual:account])continue;
            NSMutableDictionary *item=state?[state mutableCopy]:[@{@"account":account,@"enabled":@NO} mutableCopy];
            item[@"readable"]=@(state!=nil);item[@"error"]=state?@"":error.localizedDescription?:GLText(@"账号灰度文件无法解析");
            item[@"active"]=@([prefs[@"currentAccountID"] isEqual:account]);
            BOOL localHighlights=XPreferenceBool(prefs[XHighlightsPreferenceKey]) && [prefs[XHighlightsPreferenceKey] boolValue];
            // 入口配置与用户的高光偏好分开报告，关闭官方开关不代表配置缺失。
            item[@"highlightsReady"]=@([state[@"highlightsOverridesReady"] boolValue]);
            item[@"highlightsEnabled"]=@([item[@"active"] boolValue] && localHighlights);
            item[@"localSettingsReady"]=@(![item[@"active"] boolValue] ||
                (XPreferenceBool(prefs[XHighlightsPreferenceKey]) && [prefs[XGateKey] boolValue]));
            item[@"canRestore"]=@([NSFileManager.defaultManager fileExistsAtPath:XBaseline(root,account)]);
            [accounts addObject:item];if(accounts.count>=200)break;
        }
        return @{@"ok":@YES,@"container":root,@"version":[prefs[@"previousApplicationVersion"] isKindOfClass:NSString.class]?prefs[@"previousApplicationVersion"]:GLText(@"未知"),
                 @"activeAccount":[prefs[@"currentAccountID"] isKindOfClass:NSString.class]?prefs[@"currentAccountID"]:@"",
                 @"startupGate":@([prefs[XGateKey] boolValue]),@"highlightsPreference":@(XPreferenceBool(prefs[XHighlightsPreferenceKey]) && [prefs[XHighlightsPreferenceKey] boolValue]),@"accounts":accounts};
    });
}
static BOOL XWrite(NSData *data,NSString *path,BOOL rollback,NSError **error) {
#if X_GLASS_TESTING
    NSString *suffix=NSProcessInfo.processInfo.environment[@"X_GLASS_FAIL_WRITE_SUFFIX"];
    if(!rollback && suffix.length && [path hasSuffix:suffix])return NO;
    NSString *partial=NSProcessInfo.processInfo.environment[@"X_GLASS_PARTIAL_WRITE_SUFFIX"];
    if(!rollback && partial.length && [path hasSuffix:partial]){[[@"partial" dataUsingEncoding:NSUTF8StringEncoding] writeToFile:path atomically:NO];return NO;}
#endif
    NSDictionary *attributes=[NSFileManager.defaultManager attributesOfItemAtPath:path error:error];
    if(!attributes || ![data writeToFile:path options:NSDataWritingAtomic error:error])return NO;
    NSMutableDictionary *kept=[NSMutableDictionary dictionary];
    for(NSString *key in @[NSFilePosixPermissions])if(attributes[key])kept[key]=attributes[key];
#if TARGET_OS_IPHONE
    if(attributes[NSFileProtectionKey])kept[NSFileProtectionKey]=attributes[NSFileProtectionKey];
#endif
    if(![NSFileManager.defaultManager setAttributes:kept ofItemAtPath:path error:error])return NO;
    return [[NSData dataWithContentsOfFile:path] isEqual:data];
}
static NSDictionary *XChange(NSString *container,NSString *account,BOOL enabled,BOOL restore) {
    if(!XAccountValid(account))return XFailure(GLText(@"X 账号标识无效"));
    return XWithRoot(container,^NSDictionary *(NSString *root){
        NSError *error=nil;NSString *path=XAccountPath(root,account),*prefPath=XChild(root,XPreferencesRelative);
        NSData *archive=XRead(root,path,&error),*prefData=XRead(root,prefPath,&error);
        NSDictionary *state=archive?[XFeatureArchive stateFromData:archive error:&error]:nil;
        NSPropertyListFormat format=NSPropertyListBinaryFormat_v1_0;
        NSMutableDictionary *prefs=prefData?[NSPropertyListSerialization propertyListWithData:prefData options:NSPropertyListMutableContainers format:&format error:&error]:nil;
        if(!state || ![state[@"account"] isEqual:account] || ![prefs isKindOfClass:NSDictionary.class])return XFailure(error.localizedDescription?:GLText(@"X 账号配置与偏好读取失败"));
        BOOL isActive=[prefs[@"currentAccountID"] isEqual:account];
        if(isActive && prefs[XHighlightsPreferenceKey] && !XPreferenceBool(prefs[XHighlightsPreferenceKey]))return XFailure(GLText(@"X 本地高亮设置不是布尔类型，已停止修改"));
        NSString *baselinePath=XBaseline(root,account);
        NSMutableDictionary *original=[[NSDictionary dictionaryWithContentsOfFile:baselinePath] mutableCopy];
        if(!original && [NSFileManager.defaultManager fileExistsAtPath:baselinePath])return XFailure(GLText(@"X 原始设置备份无法读取，已停止修改"));
        if(restore&&!original)return XFailure(GLText(@"这个 X 账号还没有原始设置备份"));
        BOOL baselineChanged=original==nil;
        if(!original) {
            original=[@{@"account":account,@"container":root,@"archive":archive,@"gateExisted":@(prefs[XGateKey]!=nil),@"gateValue":prefs[XGateKey]?:@NO} mutableCopy];
        }
        if(![original[@"account"] isEqual:account] || ![XIdentityRoot(original[@"container"]) isEqual:XIdentityRoot(root)] || ![original[@"archive"] isKindOfClass:NSData.class])return XFailure(GLText(@"X 原始设置备份无效"));
        // 不同批次的字段分别保存首次修改前的归档，不覆盖旧版基线。
        if(!original[@"highlightsArchive"]){original[@"highlightsArchive"]=archive;baselineChanged=YES;}
        if(![original[@"highlightsArchive"] isKindOfClass:NSData.class])return XFailure(GLText(@"X 高亮原始设置备份无效"));
        if(!original[@"extensionsArchive"]){original[@"extensionsArchive"]=archive;baselineChanged=YES;}
        for(NSString *key in @[@"archive",@"highlightsArchive",@"extensionsArchive"]) {
            if(![original[key] isKindOfClass:NSData.class])return XFailure(GLText(@"X 原始设置备份无效"));
            NSDictionary *baselineState=[XFeatureArchive stateFromData:original[key] error:&error];
            if(!baselineState || ![baselineState[@"account"] isEqual:account])return XFailure(GLText(@"X 原始设置归档与账号不匹配"));
        }
        if(original[@"highlightsPreferenceCaptured"] && !XPreferenceBool(original[@"highlightsPreferenceCaptured"]))return XFailure(GLText(@"X 高亮偏好备份格式无效"));
        BOOL firstActiveOperation=![original[@"highlightsPreferenceCaptured"] boolValue];
        // 全局偏好只在首次为当前登录账号操作时记录，预设其他账号不占用它的基线。
        if(isActive && ![original[@"highlightsPreferenceCaptured"] boolValue]) {
            original[@"highlightsPreferenceCaptured"]=@YES;
            original[@"highlightsPreferenceExisted"]=prefs[XHighlightsPreferenceKey]?@YES:@NO;
            original[@"highlightsPreferenceValue"]=prefs[XHighlightsPreferenceKey]?:@NO;
            baselineChanged=YES;
        }
        if([original[@"highlightsPreferenceCaptured"] boolValue] &&
           (!XPreferenceBool(original[@"highlightsPreferenceExisted"]) || !XPreferenceBool(original[@"highlightsPreferenceValue"])))return XFailure(GLText(@"X 高亮偏好备份值无效"));
        if(baselineChanged && !XSaveRecord(original,baselinePath,&error))return XFailure(GLText(@"无法保存 X 原始设置，已停止修改"));
        NSData *newArchive=nil;
        if(restore||!enabled)newArchive=[XFeatureArchive restoreData:archive original:original[@"archive"] highlightsOriginal:original[@"highlightsArchive"] extensionsOriginal:original[@"extensionsArchive"] error:&error];
        else newArchive=archive;
        if(!restore&&newArchive)newArchive=[XFeatureArchive patchData:newArchive enabled:enabled error:&error];
        if(!newArchive)return XFailure(error.localizedDescription?:GLText(@"X 灰度改写校验失败"));
        if(isActive) {
            if(restore){if([original[@"gateExisted"] boolValue])prefs[XGateKey]=original[@"gateValue"];else [prefs removeObjectForKey:XGateKey];}
            else prefs[XGateKey]=@(enabled);
            if(restore||!enabled) {
                if([original[@"highlightsPreferenceExisted"] boolValue])prefs[XHighlightsPreferenceKey]=original[@"highlightsPreferenceValue"];
                else [prefs removeObjectForKey:XHighlightsPreferenceKey];
            } else if(firstActiveOperation || ![state[@"enabled"] boolValue] || !prefs[XHighlightsPreferenceKey]) {
                // 默认只开放官方入口，高光保持关闭；补齐已有配置时保留用户的选择。
                prefs[XHighlightsPreferenceKey]=@NO;
            }
        }
        NSData *newPrefs=isActive?[NSPropertyListSerialization dataWithPropertyList:prefs format:format options:0 error:&error]:prefData;
        if(!newPrefs)return XFailure(GLText(@"X 启动偏好无法编码"));
        if([prefs isEqual:[NSPropertyListSerialization propertyListWithData:prefData options:0 format:NULL error:NULL]])newPrefs=prefData;
        BOOL archiveChanged=![newArchive isEqual:archive],prefsChanged=![newPrefs isEqual:prefData];
        NSString *transaction=[XGlassBackupRoot() stringByAppendingPathComponent:[@"History/" stringByAppendingString:NSUUID.UUID.UUIDString]];
        if(!XSaveRecord(@{@"account":account,@"container":root,@"archive":archive,@"preferences":prefData},[transaction stringByAppendingPathComponent:@"OriginalFiles.plist"],&error))return XFailure(GLText(@"X 操作备份失败"));
        if(![XRead(root,path,&error) isEqual:archive] || ![XRead(root,prefPath,&error) isEqual:prefData])return XFailure(GLText(@"X 正在更新文件，请完全退出后重试"));
        if(archiveChanged&&!XWrite(newArchive,path,NO,&error)) {
            BOOL recovered=XWrite(archive,path,YES,NULL);
            return XFailure(recovered?GLText(@"X 灰度写入失败，已还原原文件"):GLText(@"X 灰度写入失败，请从操作备份恢复"));
        }
        if(prefsChanged&&!XWrite(newPrefs,prefPath,NO,&error)) {
            BOOL first=XWrite(archive,path,YES,NULL),second=XWrite(prefData,prefPath,YES,NULL);
            return XFailure(first&&second?GLText(@"X 启动偏好写入失败，两个文件已回滚"):GLText(@"X 写入失败，请从操作备份恢复"));
        }
        NSString *message=restore?GLText(@"已恢复这个账号的原始设置"):enabled?GLText(@"已开启这个 X 账号的液态玻璃与官方高光设置"):GLText(@"已关闭这个 X 账号的液态玻璃");
        if(!isActive)message=[message stringByAppendingString:enabled&&!restore?GLText(@"；切换到该账号后，回助手同步本地设置并重新启动 X"):GLText(@"；切换到该账号后再重新启动 X")];
        else message=[message stringByAppendingString:GLText(@"，请重新启动 X")];
        return @{@"ok":@YES,@"message":message};
    });
}
NSDictionary *XGlassSetEnabled(NSString *container,NSString *account,BOOL enabled) {return XChange(container,account,enabled,NO);}
NSDictionary *XGlassRestoreOriginal(NSString *container,NSString *account) {return XChange(container,account,NO,YES);}
