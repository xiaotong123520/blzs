#import "GlassLocalization.h"
#import "QQGlassStore.h"
#import "QQMMKV.h"
#import "Upstream/WCSandbox.h"
#import <CommonCrypto/CommonDigest.h>
#import <sys/stat.h>

static NSString *const QQSwitchKey=@"quiswitch_use_liquid_glass_system_style_key_switch";
static NSString *const QQGrayKey=@"qq_liquid_glass_enabled_key_switch";
static NSString *const QQPreferencePrefix=@"qq_liquid_glass_enabled_";
static NSString *const QQStorageSuffix=@"_mmkv.UnitedConfig.storage";

static NSDictionary *QQFailure(NSString *message) { return @{@"ok":@NO,@"message":message?:GLText(@"操作失败")}; }
static NSString *QQErrorText(NSError *error) { return error.localizedDescription?:GLText(@"无法访问目标文件"); }
static NSString *QQHash(NSData *data) {
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes,(CC_LONG)data.length,digest);
    NSMutableString *text=[NSMutableString string];
    for(NSUInteger index=0;index<sizeof(digest);index++) [text appendFormat:@"%02x",digest[index]];
    return text;
}
static BOOL QQValidAccount(NSString *account) {
    if(account.length<5 || account.length>15) return NO;
    return [account rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789"].invertedSet].location==NSNotFound;
}
static NSString *QQNormalizeRoot(NSString *path) {
    NSString *root=path.stringByStandardizingPath;
#if QQ_GLASS_TESTING
    NSString *fixture=NSProcessInfo.processInfo.environment[@"QQ_GLASS_FIXTURE"];
    if(fixture && [root isEqual:fixture.stringByStandardizingPath]) return root;
#endif
    NSString *pattern=@"^/(private/)?var/mobile/Containers/Data/Application/[A-Fa-f0-9-]{36}$";
    return [root rangeOfString:pattern options:NSRegularExpressionSearch].location!=NSNotFound?root:nil;
}
static NSString *QQChild(NSString *root,NSString *relative) { return [root stringByAppendingPathComponent:relative]; }
static NSString *QQPairPath(NSString *root,NSString *account) {
    return QQChild(root,[@"Documents/mmkv" stringByAppendingPathComponent:[account stringByAppendingString:QQStorageSuffix]]);
}
static NSString *QQPreferencesPath(NSString *root) { return QQChild(root,@"Library/Preferences/com.tencent.mqq.plist"); }

// 拒绝符号链接，所有写入始终限定在已识别的 QQ 容器中。
static BOOL QQSafePath(NSString *root,NSString *path,NSError **error) {
    if(![path hasPrefix:[root stringByAppendingString:@"/"]]) {
        if(error)*error=[NSError errorWithDomain:@"QQGlass" code:1 userInfo:@{NSLocalizedDescriptionKey:GLText(@"目标路径不在 QQ 数据目录内")}];
        return NO;
    }
    NSString *cursor=root;
    NSArray *parts=[[path substringFromIndex:root.length+1] pathComponents];
    for(NSString *part in parts) {
        cursor=[cursor stringByAppendingPathComponent:part];
        struct stat st;
        if(lstat(cursor.fileSystemRepresentation,&st)==0 && S_ISLNK(st.st_mode)) {
            if(error)*error=[NSError errorWithDomain:@"QQGlass" code:2 userInfo:@{NSLocalizedDescriptionKey:GLText(@"目标路径包含符号链接，已停止操作")}];
            return NO;
        }
    }
    return YES;
}
static NSData *QQRead(NSString *path,NSError **error) {
    struct stat st;
    if(lstat(path.fileSystemRepresentation,&st)!=0 || !S_ISREG(st.st_mode) || st.st_size<0 || st.st_size>64*1024*1024) {
        if(error)*error=[NSError errorWithDomain:@"QQGlass" code:3 userInfo:@{NSLocalizedDescriptionKey:GLText(@"文件不存在、不可读取或类型不支持")}];
        return nil;
    }
    return [NSData dataWithContentsOfFile:path options:0 error:error];
}
static NSDictionary *QQReadPreferences(NSString *root,NSPropertyListFormat *format,NSData **raw,NSError **error) {
    NSString *path=QQPreferencesPath(root);
    if(!QQSafePath(root,path,error))return nil;
    NSData *data=QQRead(path,error);
    if(!data)return nil;
    id value=[NSPropertyListSerialization propertyListWithData:data options:NSPropertyListMutableContainers format:format error:error];
    if(![value isKindOfClass:NSDictionary.class])return nil;
    if(raw)*raw=data;
    return value;
}
static NSDictionary *QQReadAccount(NSString *root,NSString *account,NSError **error) {
    if(!QQValidAccount(account))return nil;
    NSString *path=QQPairPath(root,account);
    if(!QQSafePath(root,path,error)||!QQSafePath(root,[path stringByAppendingString:@".crc"],error))return nil;
    NSData *data=QQRead(path,error),*crc=data?QQRead([path stringByAppendingString:@".crc"],error):nil;
    if(!data||!crc)return nil;
    NSDictionary *entries=[QQMMKV entriesFromData:data metadata:crc error:error];
    if(!entries)return nil;
    NSData *style=entries[QQSwitchKey];
    if(style && (style.length!=1 || ((const uint8_t *)style.bytes)[0]>1)) {
        if(error)*error=[NSError errorWithDomain:@"QQGlass" code:5 userInfo:@{NSLocalizedDescriptionKey:GLText(@"系统开关样式不是布尔格式，未修改文件")}];
        return nil;
    }
    NSData *value=entries[QQGrayKey];
    if(value && (value.length!=1 || ((const uint8_t *)value.bytes)[0]>1)) {
        if(error)*error=[NSError errorWithDomain:@"QQGlass" code:4 userInfo:@{NSLocalizedDescriptionKey:GLText(@"目标灰度项不是已知的布尔格式")}];
        return nil;
    }
    return @{@"data":data,@"crc":crc,@"stylePresent":@(style!=nil),@"styleValue":style?:NSData.data,@"grayPresent":@(value!=nil),@"grayValue":value?:NSData.data};
}
static NSDictionary *QQWithAccess(NSString *container,NSDictionary *(^operation)(NSString *)) {
    NSString *root=QQNormalizeRoot(container);
    if(!root)return QQFailure(GLText(@"QQ 数据目录无效，请重新定位"));
    NSString *reason=nil;
    int64_t handle=WCGrantAccess(root,&reason);
    if(handle<0)return QQFailure([GLText(@"无法访问 QQ 数据目录。请检查连接设置里的 App Groups 或 hotd0g。\n") stringByAppendingString:reason?:@""]);
    NSDictionary *result;
    @try { result=operation(root); }
    @catch(NSException *exception) { result=QQFailure(exception.reason); }
    @finally { WCReleaseAccess(handle); }
    return result?:QQFailure(GLText(@"未取得操作结果"));
}
static NSString *QQResourceRoot(void) {
#if QQ_GLASS_TESTING
    NSString *fixture=NSProcessInfo.processInfo.environment[@"QQ_GLASS_RESOURCES"];
    if(fixture)return fixture;
#endif
    return NSBundle.mainBundle.resourcePath;
}
static NSArray *QQResourceManifest(void) {
    NSData *data=[NSData dataWithContentsOfFile:[QQResourceRoot() stringByAppendingPathComponent:@"AnimationManifest.json"]];
    id manifest=data?[NSJSONSerialization JSONObjectWithData:data options:0 error:nil]:nil;
    return [manifest isKindOfClass:NSArray.class]?manifest:nil;
}
static NSDictionary *QQCacheState(NSString *root,BOOL repair) {
    NSArray *manifest=QQResourceManifest();
    if(!manifest.count)return QQFailure(GLText(@"应用内置动画资源不完整，请重新安装本工具"));
    NSUInteger missing=0,filled=0;
    NSMutableArray *missingNames=[NSMutableArray array];
    NSFileManager *fs=NSFileManager.defaultManager;
    for(NSDictionary *item in manifest) {
        NSString *relative=item[@"path"];
        if(![relative hasPrefix:@"TabbarAnimation/"] || [relative.pathComponents containsObject:@".."] || ![relative.pathExtension isEqual:@"json"])return QQFailure(GLText(@"内置资源目录不合法"));
        NSString *target=QQChild(root,[@"Library/Caches" stringByAppendingPathComponent:relative]);
        NSError *error=nil;
        if(!QQSafePath(root,target,&error))return QQFailure(QQErrorText(error));
        struct stat st;
        if(lstat(target.fileSystemRepresentation,&st)==0) {
            // 用户要求：已有文件一律保留，不覆盖，也不按哈希替换。
            if(!S_ISREG(st.st_mode))return QQFailure(GLText(@"动画缓存中存在非普通文件，已停止补齐"));
            continue;
        }
        missing++;
        [missingNames addObject:relative];
        if(!repair)continue;
        NSData *source=[NSData dataWithContentsOfFile:[QQResourceRoot() stringByAppendingPathComponent:relative]];
        if(!source || ![QQHash(source) isEqual:item[@"sha256"]])return QQFailure(GLText(@"内置动画资源校验失败"));
        if(![fs createDirectoryAtPath:target.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:&error])return QQFailure(QQErrorText(error));
        // 使用排他创建防止检查后出现的新文件被覆盖。
        if(![source writeToFile:target options:NSDataWritingWithoutOverwriting error:&error]) {
            if([fs fileExistsAtPath:target])continue;
            return QQFailure(QQErrorText(error));
        }
        if(![[NSData dataWithContentsOfFile:target] isEqual:source])return QQFailure(GLText(@"动画文件写入后回读失败"));
        filled++;
    }
    return @{@"ok":@YES,@"total":@(manifest.count),@"missing":@(repair?0:missing),@"filled":@(filled),@"missingNames":missingNames};
}
NSString *QQGlassBackupRoot(void) {
#if QQ_GLASS_TESTING
    NSString *fixture=NSProcessInfo.processInfo.environment[@"QQ_GLASS_BACKUP_ROOT"];
    if(fixture)return fixture;
#endif
    NSString *documents=[NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES) firstObject];
    return [documents stringByAppendingPathComponent:@"Backups"];
}
static NSString *QQBaselinePath(NSString *root,NSString *account) {
    NSString *identity=[NSString stringWithFormat:@"%@/%@",root,account];
    NSString *directory=[QQGlassBackupRoot() stringByAppendingPathComponent:@"OriginalSettings"];
    return [directory stringByAppendingPathComponent:[QQHash([identity dataUsingEncoding:NSUTF8StringEncoding]) stringByAppendingString:@".plist"]];
}
static BOOL QQSavePlist(NSDictionary *value,NSString *path,NSError **error) {
    if(![NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:error])return NO;
    NSData *data=[NSPropertyListSerialization dataWithPropertyList:value format:NSPropertyListBinaryFormat_v1_0 options:0 error:error];
    return data && [data writeToFile:path options:NSDataWritingAtomic error:error];
}
static NSDictionary *QQStateUnlocked(NSString *root) {
    NSError *error=nil;
    NSDictionary *preferences=QQReadPreferences(root,NULL,NULL,&error);
    if(!preferences)return QQFailure(QQErrorText(error));
    NSString *directory=QQChild(root,@"Documents/mmkv");
    if(!QQSafePath(root,directory,&error))return QQFailure(QQErrorText(error));
    NSArray *names=[NSFileManager.defaultManager contentsOfDirectoryAtPath:directory error:&error];
    if(!names)return QQFailure(QQErrorText(error));
    NSMutableArray *accounts=[NSMutableArray array];
    for(NSString *name in names) {
        if(![name hasSuffix:QQStorageSuffix])continue;
        NSString *account=[name substringToIndex:name.length-QQStorageSuffix.length];
        if(!QQValidAccount(account))continue;
        NSError *accountError=nil;
        NSDictionary *value=QQReadAccount(root,account,&accountError);
        NSData *gray=value[@"grayValue"];
        BOOL enabled=gray.length==1 && ((const uint8_t *)gray.bytes)[0]==1;
        BOOL userEnabled=[preferences[[QQPreferencePrefix stringByAppendingString:account]] boolValue];
        [accounts addObject:@{@"uin":account,@"styleEnabled":@([value[@"styleValue"] isEqual:[NSData dataWithBytes:"\1" length:1]]),@"grayEnabled":@(enabled),@"userEnabled":@(userEnabled),@"readable":@(value!=nil),@"error":accountError.localizedDescription?:@"",@"canRestore":@([NSFileManager.defaultManager fileExistsAtPath:QQBaselinePath(root,account)])}];
    }
    [accounts sortUsingComparator:^NSComparisonResult(NSDictionary *a,NSDictionary *b){return [a[@"uin"] compare:b[@"uin"] options:NSNumericSearch];}];
    NSDictionary *cache=QQCacheState(root,NO);
    return @{@"ok":@YES,@"container":root,@"accounts":accounts,@"cache":cache,@"version":preferences[@"lastRunningAppVersion"]?:preferences[@"BundleOfflineFilesWholeVersion"]?:GLText(@"未知"),@"theme":preferences[@"QUITheme_lastestThemeId"]?:@0};
}
static BOOL QQWritePreservingAttributes(NSData *data,NSString *path,NSError **error) {
#if QQ_GLASS_TESTING
    static BOOL injected=NO;
    NSString *suffix=NSProcessInfo.processInfo.environment[@"QQ_GLASS_FAIL_WRITE_SUFFIX"];
    if(!injected && suffix.length && [path hasSuffix:suffix]) {
        injected=YES;
        if(error)*error=[NSError errorWithDomain:@"QQGlass.Test" code:100 userInfo:@{NSLocalizedDescriptionKey:GLText(@"模拟第二文件写入失败")}];
        return NO;
    }
#endif
    NSDictionary *attributes=[NSFileManager.defaultManager attributesOfItemAtPath:path error:error];
    if(!attributes)return NO;
    if(![data writeToFile:path options:NSDataWritingAtomic error:error])return NO;
    NSMutableDictionary *keep=[NSMutableDictionary dictionary];
    if(attributes[NSFilePosixPermissions])keep[NSFilePosixPermissions]=attributes[NSFilePosixPermissions];
#if TARGET_OS_IPHONE
    if(attributes[NSFileProtectionKey])keep[NSFileProtectionKey]=attributes[NSFileProtectionKey];
#endif
    return !keep.count || [NSFileManager.defaultManager setAttributes:keep ofItemAtPath:path error:error];
}
static NSDictionary *QQApplyUnlocked(NSString *root,NSString *account,BOOL enabled,BOOL restore) {
    if(!QQValidAccount(account))return QQFailure(GLText(@"请选择有效的 QQ 账号"));
    NSError *error=nil;
    NSDictionary *original=QQReadAccount(root,account,&error);
    if(!original)return QQFailure(QQErrorText(error));
    NSPropertyListFormat format=NSPropertyListBinaryFormat_v1_0;
    NSData *originalPreferences=nil;
    NSDictionary *preferences=QQReadPreferences(root,&format,&originalPreferences,&error);
    if(!preferences)return QQFailure(QQErrorText(error));
    NSString *preferenceKey=[QQPreferencePrefix stringByAppendingString:account];
    NSString *baselinePath=QQBaselinePath(root,account);
    NSDictionary *baseline=[NSDictionary dictionaryWithContentsOfFile:baselinePath];
    if(restore && !baseline)return QQFailure(GLText(@"这个账号还没有可恢复的原始设置"));
    if(!baseline) {
        id preference=preferences[preferenceKey];
        baseline=@{@"account":account,@"container":root,@"grayPresent":original[@"grayPresent"],@"grayValue":original[@"grayValue"],@"preferencePresent":@(preference!=nil),@"preferenceValue":preference?:@NO};
        if(!QQSavePlist(baseline,baselinePath,&error))return QQFailure([GLText(@"无法保存原始设置：") stringByAppendingString:QQErrorText(error)]);
    }
    if(![baseline[@"account"] isEqual:account] || ![baseline[@"container"] isEqual:root])return QQFailure(GLText(@"原始设置与当前账号目录不匹配"));
    // 旧备份首次修改样式时补记原值，直接恢复旧备份则保留当前样式。
    if(!restore && !baseline[@"stylePresent"]) {
        NSMutableDictionary *updated=[baseline mutableCopy];
        updated[@"stylePresent"]=original[@"stylePresent"];
        updated[@"styleValue"]=original[@"styleValue"];
        if(!QQSavePlist(updated,baselinePath,&error))return QQFailure(QQErrorText(error));
        baseline=updated;
    }
    uint8_t byte=enabled?1:0;
    NSData *newValue=restore?([baseline[@"grayPresent"] boolValue]?baseline[@"grayValue"]:nil):[NSData dataWithBytes:&byte length:1];
    NSDictionary *pair=[QQMMKV pairFromData:original[@"data"] metadata:original[@"crc"] key:QQGrayKey value:newValue error:&error];
    if(!pair)return QQFailure(QQErrorText(error));
    if(!restore || baseline[@"stylePresent"]) {
        NSData *style=restore?([baseline[@"stylePresent"] boolValue]?baseline[@"styleValue"]:nil):newValue;
        pair=[QQMMKV pairFromData:pair[@"data"] metadata:pair[@"crc"] key:QQSwitchKey value:style error:&error];
        if(!pair)return QQFailure(QQErrorText(error));
    }
    NSMutableDictionary *newPreferences=[preferences mutableCopy];
    if(restore) {
        if([baseline[@"preferencePresent"] boolValue])newPreferences[preferenceKey]=baseline[@"preferenceValue"];
        else [newPreferences removeObjectForKey:preferenceKey];
    } else newPreferences[preferenceKey]=@(enabled);
    NSData *preferencesData=[NSPropertyListSerialization dataWithPropertyList:newPreferences format:format options:0 error:&error];
    if(!preferencesData)return QQFailure(QQErrorText(error));
    NSDictionary *cache=@{@"ok":@YES,@"filled":@0};
    if(enabled && !restore) {
        cache=QQCacheState(root,YES);
        if(![cache[@"ok"] boolValue])return cache;
    }
    NSString *path=QQPairPath(root,account);
    NSArray *paths=@[path,[path stringByAppendingString:@".crc"],QQPreferencesPath(root)];
    NSArray *oldValues=@[original[@"data"],original[@"crc"],originalPreferences];
    NSArray *newValues=@[pair[@"data"],pair[@"crc"],preferencesData];
    NSString *backup=[QQGlassBackupRoot() stringByAppendingPathComponent:[NSString stringWithFormat:@"%@-%@",account,NSUUID.UUID.UUIDString]];
    if(![NSFileManager.defaultManager createDirectoryAtPath:backup withIntermediateDirectories:YES attributes:nil error:&error])return QQFailure(QQErrorText(error));
    for(NSUInteger index=0;index<paths.count;index++) {
        if(![oldValues[index] writeToFile:[backup stringByAppendingPathComponent:[NSString stringWithFormat:@"%lu.backup",(unsigned long)index]] options:NSDataWritingAtomic error:&error])return QQFailure(QQErrorText(error));
    }
    NSDictionary *journal=@{@"account":account,@"container":root,@"paths":paths,@"date":NSDate.date,@"pending":@YES};
    if(!QQSavePlist(journal,[backup stringByAppendingPathComponent:@"Transaction.plist"],&error))return QQFailure(QQErrorText(error));
    // 写入前再次比较三个源文件，避免覆盖 QQ 或其他工具的新修改。
    for(NSUInteger index=0;index<paths.count;index++) if(![[NSData dataWithContentsOfFile:paths[index]] isEqual:oldValues[index]])return QQFailure(GLText(@"QQ 配置在读取后发生变化，请完全退出 QQ 后重试"));
    NSMutableIndexSet *written=[NSMutableIndexSet indexSet];
    for(NSUInteger index=0;index<paths.count;index++) {
        if([newValues[index] isEqual:oldValues[index]])continue;
        [written addIndex:index];
        if(!QQWritePreservingAttributes(newValues[index],paths[index],&error))break;
    }
    if(!error) {
        for(NSUInteger index=0;index<paths.count;index++) if(![[NSData dataWithContentsOfFile:paths[index]] isEqual:newValues[index]]) {
            error=[NSError errorWithDomain:@"QQGlass" code:6 userInfo:@{NSLocalizedDescriptionKey:GLText(@"写入后的文件回读不一致")}];break;
        }
    }
    if(error) {
        __block BOOL rolledBack=YES;
        [written enumerateIndexesUsingBlock:^(NSUInteger index,BOOL *stop){NSError *rollbackError=nil;if(!QQWritePreservingAttributes(oldValues[index],paths[index],&rollbackError))rolledBack=NO;}];
        if(rolledBack) {
            NSMutableDictionary *rolled=[journal mutableCopy];rolled[@"pending"]=@NO;rolled[@"rolledBack"]=@YES;
            QQSavePlist(rolled,[backup stringByAppendingPathComponent:@"Transaction.plist"],NULL);
        }
        return QQFailure([NSString stringWithFormat:@"%@。%@",QQErrorText(error),rolledBack?GLText(@"已恢复本次操作前的文件"):GLText(@"恢复未全部完成，原文件保存在本工具的 Backups 中")]);
    }
    NSMutableDictionary *complete=[journal mutableCopy];complete[@"pending"]=@NO;
    QQSavePlist(complete,[backup stringByAppendingPathComponent:@"Transaction.plist"],NULL);
    return @{@"ok":@YES,@"message":restore?GLText(@"已恢复这个账号的原始设置"):enabled?GLText(@"已开启，请重新启动 QQ"):GLText(@"已关闭，请重新启动 QQ"),@"filled":cache[@"filled"]?:@0,@"backup":backup};
}

NSDictionary *QQGlassEnvironment(void) {
    NSDictionary *environment=WCSandboxEnvironment();
    return @{@"groups":environment[@"groups"]?:@[],@"ready":environment[@"ready"]?:@YES,@"system":NSProcessInfo.processInfo.operatingSystemVersionString};
}
NSDictionary *QQGlassDiscover(void) {
    NSString *diagnostic=nil;
    NSString *container=GlassDataContainerForBundleIdentifier(@"com.tencent.mqq", &diagnostic);
    diagnostic=[[(diagnostic?:@"") stringByReplacingOccurrencesOfString:GLText(@"微信") withString:@"QQ"] stringByReplacingOccurrencesOfString:@"WeChat" withString:@"QQ"];
    if(!container)return @{@"ok":@NO,@"message":GLText(@"未找到 QQ 数据目录，请确认 QQ 已安装并登录过"),@"diagnostic":diagnostic};
    NSString *root=QQNormalizeRoot(container);
    if(!root)return QQFailure(GLText(@"发现接口返回的 QQ 数据目录不合法"));
    return @{@"ok":@YES,@"container":root,@"diagnostic":diagnostic};
}
NSDictionary *QQGlassInspect(NSString *container) {
    @synchronized(QQMMKV.class){return QQWithAccess(container,^NSDictionary *(NSString *root){return QQStateUnlocked(root);});}
}
NSDictionary *QQGlassSetEnabled(NSString *container,NSString *account,BOOL enabled) {
    @synchronized(QQMMKV.class){return QQWithAccess(container,^NSDictionary *(NSString *root){return QQApplyUnlocked(root,account,enabled,NO);});}
}
NSDictionary *QQGlassRepairCache(NSString *container) {
    @synchronized(QQMMKV.class){return QQWithAccess(container,^NSDictionary *(NSString *root){return QQCacheState(root,YES);});}
}
NSDictionary *QQGlassRestoreOriginal(NSString *container,NSString *account) {
    @synchronized(QQMMKV.class){return QQWithAccess(container,^NSDictionary *(NSString *root){return QQApplyUnlocked(root,account,NO,YES);});}
}
