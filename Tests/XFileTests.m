#import <Foundation/Foundation.h>
#import "XFeatureArchive.h"
#import "XGlassStore.h"

static NSUInteger checkCount=0;
static void Check(BOOL value,NSString *message){if(!value){fprintf(stderr,"FAIL: %s\n",message.UTF8String);exit(1);}checkCount++;}
@interface XFixtureValue:NSObject<NSCoding>
@property(nonatomic,strong) id value;
@end
@implementation XFixtureValue
- (void)encodeWithCoder:(NSCoder *)c{[c encodeObject:self.value forKey:@"value"];}
- (instancetype)initWithCoder:(NSCoder *)c{if((self=[super init]))self.value=[c decodeObjectForKey:@"value"];return self;}
@end
@interface XFixtureConfig:NSObject<NSCoding>
@property(nonatomic,strong) NSDictionary *values;
@end
@implementation XFixtureConfig
- (void)encodeWithCoder:(NSCoder *)c{[c encodeObject:self.values forKey:@"values"];}
- (instancetype)initWithCoder:(NSCoder *)c{if((self=[super init]))self.values=[c decodeObjectForKey:@"values"];return self;}
@end
@interface XFixtureRoot:NSObject<NSCoding>
@property(nonatomic,copy) NSString *accountID;
@property(nonatomic,strong) XFixtureConfig *config;
@property(nonatomic,strong) XFixtureConfig *overrideConfig;
@end
@implementation XFixtureRoot
- (void)encodeWithCoder:(NSCoder *)c{[c encodeObject:self.accountID forKey:@"accountID"];[c encodeObject:self.config forKey:@"config"];[c encodeObject:self.overrideConfig forKey:@"overrideConfig"];}
- (instancetype)initWithCoder:(NSCoder *)c{if((self=[super init])){self.accountID=[c decodeObjectForKey:@"accountID"];self.config=[c decodeObjectForKey:@"config"];self.overrideConfig=[c decodeObjectForKey:@"overrideConfig"];}return self;}
@end
static XFixtureValue *Value(id raw){XFixtureValue *v=[XFixtureValue new];v.value=raw;return v;}
static NSData *Encode(XFixtureRoot *r){
    NSKeyedArchiver *a=[[NSKeyedArchiver alloc] initRequiringSecureCoding:NO];
    [a setClassName:@"TFSFeatureSwitches" forClass:XFixtureRoot.class];
    [a setClassName:@"TFSFeatureSwitchesConfig" forClass:XFixtureConfig.class];
    [a setClassName:@"TFSFeatureSwitchesValue" forClass:XFixtureValue.class];
    [a encodeObject:r forKey:NSKeyedArchiveRootObjectKey];[a finishEncoding];return a.encodedData;
}
static NSData *Fixture(NSString *account,BOOL withOverride){
    XFixtureRoot *r=[XFixtureRoot new];r.accountID=account;r.config=[XFixtureConfig new];
    r.config.values=@{@"unrelated.alpha":Value(@"preserved"),@"unrelated.beta":Value(@42)};
    if(withOverride){r.overrideConfig=[XFixtureConfig new];r.overrideConfig.values=@{@"unrelated.override":Value(@"keep")};}
    return Encode(r);
}
static XFixtureRoot *Decode(NSData *data){
    NSKeyedUnarchiver *u=[[NSKeyedUnarchiver alloc] initForReadingFromData:data error:NULL];u.requiresSecureCoding=NO;
    [u setClass:XFixtureRoot.class forClassName:@"TFSFeatureSwitches"];
    [u setClass:XFixtureConfig.class forClassName:@"TFSFeatureSwitchesConfig"];
    [u setClass:XFixtureValue.class forClassName:@"TFSFeatureSwitchesValue"];
    return [u decodeObjectForKey:NSKeyedArchiveRootObjectKey];
}
static NSData *WithValues(NSData *data,NSDictionary *server,NSDictionary *overrides){
    XFixtureRoot *r=Decode(data);
    NSMutableDictionary *values=[r.config.values mutableCopy];
    for(NSString *key in server)values[key]=Value(server[key]);
    r.config.values=values;
    if(overrides){
        if(!r.overrideConfig)r.overrideConfig=[XFixtureConfig new];
        values=[r.overrideConfig.values mutableCopy]?:[NSMutableDictionary dictionary];
        for(NSString *key in overrides)values[key]=Value(overrides[key]);
        r.overrideConfig.values=values;
    }
    return Encode(r);
}
static NSDictionary *RawOverrides(NSData *data){
    NSMutableDictionary *raw=[NSMutableDictionary dictionary];
    [Decode(data).overrideConfig.values enumerateKeysAndObjectsUsingBlock:^(NSString *key,XFixtureValue *value,BOOL *stop){raw[key]=value.value;}];
    return raw;
}
static NSString *BaselinePath(NSString *root,NSString *account){
    NSString *directory=[root stringByAppendingPathComponent:@"Backups/OriginalSettings"];
    for(NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:directory error:NULL]){
        NSString *path=[directory stringByAppendingPathComponent:name];
        if([[NSDictionary dictionaryWithContentsOfFile:path][@"account"] isEqual:account])return path;
    }
    return nil;
}
int main(int argc,char **argv){@autoreleasepool{
    NSError *error=nil;
    NSData *original=Fixture(@"account_A-12345",YES),*enabled=[XFeatureArchive patchData:original enabled:YES error:&error];
    Check(enabled!=nil,error.localizedDescription);
    Check([[XFeatureArchive stateFromData:enabled error:&error][@"enabled"] boolValue],@"两个条件同时开启");
    XFixtureRoot *decoded=Decode(enabled);
    Check([decoded.accountID isEqual:@"account_A-12345"],@"官方解档保留账号");
    Check([[(XFixtureValue *)decoded.overrideConfig.values[XGlassMainKey] value] boolValue],@"官方解档可读取主开关");
    Check([[(XFixtureValue *)decoded.overrideConfig.values[XGlassSecondKey] value] length]==156,@"官方解档可读取第二条件");
    Check([[(XFixtureValue *)decoded.config.values[@"unrelated.alpha"] value] isEqual:@"preserved"],@"保留服务器原始配置");
    Check([[(XFixtureValue *)decoded.overrideConfig.values[@"unrelated.override"] value] isEqual:@"keep"],@"保留其他覆盖值");
    NSData *restored=[XFeatureArchive restoreData:enabled original:original error:&error];decoded=Decode(restored);
    Check(decoded.overrideConfig.values[XGlassMainKey]==nil && decoded.overrideConfig.values[XGlassSecondKey]==nil,@"恢复原本不存在的两个覆盖键");
    Check(decoded.overrideConfig.values.count==1,@"恢复不影响其他覆盖键");
    Check([XFeatureArchive restoreData:enabled original:Fixture(@"another-12345",NO) error:&error]==nil,@"拒绝跨账号恢复");
    Check([XFeatureArchive patchData:[@"bad" dataUsingEncoding:NSUTF8StringEncoding] enabled:YES error:&error]==nil,@"拒绝损坏归档");

    Check([XGlassNoHighlightsKey isEqual:@"ios_liquid_glass_tab_bar_no_highlights_enabled"] && [XGlassHighlightsSettingKey isEqual:@"ios_liquid_glass_tab_bar_highlights_setting_enabled"],@"新增键与已验证客户端名称一致");
    NSDictionary *raw=RawOverrides(enabled);
    Check(CFGetTypeID((__bridge CFTypeRef)raw[XGlassNoHighlightsKey])==CFBooleanGetTypeID() && [raw[XGlassNoHighlightsKey] boolValue],@"官方高光入口要求第一项为布尔 true");
    Check(CFGetTypeID((__bridge CFTypeRef)raw[XGlassHighlightsSettingKey])==CFBooleanGetTypeID() && [raw[XGlassHighlightsSettingKey] boolValue],@"强制覆盖高亮设置项，类型为布尔 true");
    Check([[XFeatureArchive stateFromData:enabled error:&error][@"highlightsOverridesReady"] boolValue],@"两项覆盖满足高亮配置条件");
    NSData *serverDefaults=WithValues(original,@{XGlassNoHighlightsKey:@YES,XGlassHighlightsSettingKey:@YES},nil);
    Check(![[XFeatureArchive stateFromData:serverDefaults error:&error][@"highlightsOverridesReady"] boolValue],@"服务端当前值正确也不能代替显式覆盖");
    NSData *forced=[XFeatureArchive patchData:serverDefaults enabled:YES error:&error];
    Check([RawOverrides(forced)[XGlassNoHighlightsKey] isEqual:@YES] && [RawOverrides(forced)[XGlassHighlightsSettingKey] isEqual:@YES],@"服务器默认值相同时仍追加两个覆盖键");
    NSData *highlightsOriginal=WithValues(original,@{XGlassNoHighlightsKey:@YES,XGlassHighlightsSettingKey:@YES},@{XGlassNoHighlightsKey:@YES,XGlassHighlightsSettingKey:@NO});
    NSData *highlightsOn=[XFeatureArchive patchData:highlightsOriginal enabled:YES error:&error];
    Check([RawOverrides(highlightsOn)[XGlassNoHighlightsKey] isEqual:@YES] && [RawOverrides(highlightsOn)[XGlassHighlightsSettingKey] isEqual:@YES],@"已有相反灰度值会被覆盖");
    Check([[(XFixtureValue *)Decode(highlightsOn).config.values[XGlassNoHighlightsKey] value] isEqual:@YES],@"不修改服务器配置中共享的 true 对象");
    NSData *again=[XFeatureArchive patchData:highlightsOn enabled:YES error:&error];
    Check([RawOverrides(again) isEqual:RawOverrides(highlightsOn)],@"重复开启的目标值与其他覆盖值保持一致");
    Check([again isEqual:highlightsOn],@"重复开启不追加对象或重编码归档");
    NSArray *extensionKeys=@[XGlassQuickComposerKey,XGlassPostZoomKey,XGlassScrollStepsKey,XGlassJetfuelKey];
    Check([extensionKeys isEqual:@[@"ios_liquid_glass_redesign_quick_composer_enabled",@"ios_liquid_glass_post_zoom_enabled",@"ios_liquid_glass_coverage_scroll_steps_enabled",@"ios_jetfuel_liquid_glass_enabled"]],@"四项扩展键对应已发现的客户端名称");
    for(NSString *key in extensionKeys)Check([raw[key] isEqual:@YES] && CFGetTypeID((__bridge CFTypeRef)raw[key])==CFBooleanGetTypeID(),@"扩展项写入真实布尔 true");
    Check([[XFeatureArchive stateFromData:enabled error:&error][@"configurationReady"] boolValue],@"七项布尔覆盖和兼容字符串齐全");
    XFixtureRoot *serverBaseRoot=Decode(enabled);
    NSMutableDictionary *serverBase=[serverBaseRoot.config.values mutableCopy],*localBase=[serverBaseRoot.overrideConfig.values mutableCopy];
    for(NSString *key in @[XGlassMainKey,XGlassSecondKey]){serverBase[key]=localBase[key];[localBase removeObjectForKey:key];}
    serverBaseRoot.config.values=serverBase;serverBaseRoot.overrideConfig.values=localBase;
    NSDictionary *serverBaseState=[XFeatureArchive stateFromData:Encode(serverBaseRoot) error:&error];
    Check([serverBaseState[@"enabled"] boolValue] && ![serverBaseState[@"configurationReady"] boolValue],@"服务端主开关和兼容字符串不代替持久覆盖");
    NSData *serverExtensions=WithValues(original,@{XGlassQuickComposerKey:@YES,XGlassPostZoomKey:@YES,XGlassScrollStepsKey:@YES,XGlassJetfuelKey:@YES},nil);
    Check(![[XFeatureArchive stateFromData:serverExtensions error:&error][@"extensionsOverridesReady"] boolValue],@"服务端扩展默认值不能代替显式覆盖");
    for(NSNumber *n in @[@NO,@YES])for(NSNumber *s in @[@NO,@YES]) {
        NSData *matrix=WithValues(enabled,nil,@{XGlassNoHighlightsKey:n,XGlassHighlightsSettingKey:s});
        Check([[XFeatureArchive stateFromData:matrix error:&error][@"highlightsOverridesReady"] boolValue]==(n.boolValue&&s.boolValue),@"官方入口四种灰度组合");
    }
    NSData *noOverrides=Fixture(@"account_A-12345",NO);
    NSData *noOverridesOn=[XFeatureArchive patchData:noOverrides enabled:YES error:&error];
    Check(Decode([XFeatureArchive restoreData:noOverridesOn original:noOverrides error:&error]).overrideConfig==nil,@"恢复删除原本不存在的整个覆盖配置");
    NSData *later=WithValues(highlightsOn,nil,@{@"server.later":@"keep-later"});
    NSData *highlightsRestored=[XFeatureArchive restoreData:later original:highlightsOriginal error:&error];
    raw=RawOverrides(highlightsRestored);
    Check([raw[XGlassNoHighlightsKey] isEqual:@YES] && [raw[XGlassHighlightsSettingKey] isEqual:@NO],@"恢复新增项原有的相反值");
    Check([raw[@"server.later"] isEqual:@"keep-later"] && [raw[@"unrelated.override"] isEqual:@"keep"],@"恢复保留后续无关覆盖项");
    Check(!raw[XGlassMainKey] && !raw[XGlassSecondKey],@"恢复保留原有主开关和第二条件语义");
    NSData *split=[XFeatureArchive restoreData:later original:original highlightsOriginal:highlightsOriginal error:&error];
    Check([RawOverrides(split)[XGlassNoHighlightsKey] isEqual:@YES] && !RawOverrides(split)[XGlassMainKey],@"分别从旧版基线和首次高亮基线恢复");
    Check(![XFeatureArchive restoreData:enabled original:original highlightsOriginal:Fixture(@"another-12345",NO) error:&error],@"拒绝跨账号高亮基线");
    NSData *extensionBaseline=WithValues(highlightsOn,nil,@{XGlassQuickComposerKey:@NO,XGlassJetfuelKey:@NO});
    NSData *threeBatches=[XFeatureArchive restoreData:later original:original highlightsOriginal:highlightsOriginal extensionsOriginal:extensionBaseline error:&error];
    raw=RawOverrides(threeBatches);
    Check([raw[XGlassNoHighlightsKey] isEqual:@YES] && [raw[XGlassHighlightsSettingKey] isEqual:@NO] && [raw[XGlassQuickComposerKey] isEqual:@NO] && [raw[XGlassPostZoomKey] isEqual:@YES] && [raw[XGlassJetfuelKey] isEqual:@NO] && !raw[XGlassMainKey],@"三批字段分别还原各自基线");
    Check([raw[@"server.later"] isEqual:@"keep-later"],@"三批恢复保留后续无关变化");
    Check(![XFeatureArchive restoreData:enabled original:original highlightsOriginal:original extensionsOriginal:Fixture(@"another-12345",NO) error:&error],@"拒绝跨账号扩展基线");
    for(NSString *key in [@[XGlassNoHighlightsKey,XGlassHighlightsSettingKey] arrayByAddingObjectsFromArray:extensionKeys])for(id invalid in @[@"true",@1]){
        NSData *bad=WithValues(original,nil,@{key:invalid});
        Check(![XFeatureArchive stateFromData:bad error:&error],@"拒绝字符串或整数型高亮灰度");
        Check(![XFeatureArchive patchData:bad enabled:YES error:&error],@"类型异常不继续改写");
        Check(![XFeatureArchive restoreData:enabled original:bad error:&error],@"异常原始值不写回归档");
    }
    XFixtureRoot *legacyRoot=Decode(enabled);
    NSMutableDictionary *legacyValues=[legacyRoot.overrideConfig.values mutableCopy];
    [legacyValues removeObjectForKey:XGlassNoHighlightsKey];[legacyValues removeObjectForKey:XGlassHighlightsSettingKey];legacyRoot.overrideConfig.values=legacyValues;
    NSDictionary *legacyState=[XFeatureArchive stateFromData:Encode(legacyRoot) error:&error];
    Check([legacyState[@"enabled"] boolValue] && ![legacyState[@"highlightsOverridesReady"] boolValue],@"区分旧版已开启玻璃与尚未补齐高亮");

    NSFileManager *fs=NSFileManager.defaultManager;NSString *root=[NSTemporaryDirectory() stringByAppendingPathComponent:[@"XGlassFixture-" stringByAppendingString:NSUUID.UUID.UUIDString]];
    setenv("X_GLASS_FIXTURE",root.UTF8String,1);setenv("X_GLASS_BACKUP_ROOT",[root stringByAppendingPathComponent:@"Backups"].UTF8String,1);
    NSString *directory=[root stringByAppendingPathComponent:@"Documents/com.twitter.TFSFeatureSwitches.config"],*prefPath=[root stringByAppendingPathComponent:@"Library/Preferences/com.atebits.Tweetie2.plist"];
    [fs createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:NULL];
    [fs createDirectoryAtPath:prefPath.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *a=[directory stringByAppendingPathComponent:@"app.featureswitches.4.account_A-12345"],*b=[directory stringByAppendingPathComponent:@"app.featureswitches.4.account_B-98765"];
    [original writeToFile:a atomically:YES];[Fixture(@"account_B-98765",NO) writeToFile:b atomically:YES];
    [@{@"currentAccountID":@"account_A-12345",@"previousApplicationVersion":@"12.53",@"T1LiquidGlassRedesignPersistedGate":@NO,@"LiquidGlassTabBarHighlightsEnabled":@NO,@"unrelated":@"keep"} writeToFile:prefPath atomically:YES];
    NSData *bOriginal=[NSData dataWithContentsOfFile:b],*prefOriginal=[NSData dataWithContentsOfFile:prefPath];
    NSString *userBackup=[a stringByAppendingString:@".se2highlightbak"];
    [original writeToFile:userBackup atomically:YES];
    NSDictionary *initial=XGlassInspect(root);
    Check([initial[@"ok"] boolValue] && [initial[@"accounts"] count]==2,@"读取账号并忽略用户的 se2highlightbak 备份");
    Check([prefOriginal isEqual:[NSData dataWithContentsOfFile:prefPath]] && [original isEqual:[NSData dataWithContentsOfFile:a]],@"检测不写账号文件或本地偏好");
    Check(![fs fileExistsAtPath:[root stringByAppendingPathComponent:@"Backups"]],@"检测不创建或迁移原始备份");
    NSDictionary *reply=XGlassSetEnabled(root,@"account_A-12345",YES);Check([reply[@"ok"] boolValue],reply[@"message"]);
    Check([[NSDictionary dictionaryWithContentsOfFile:prefPath][@"T1LiquidGlassRedesignPersistedGate"] boolValue],@"当前账号开启时准备启动缓存");
    Check([bOriginal isEqual:[NSData dataWithContentsOfFile:b]],@"不修改其他账号文件");
    NSDictionary *activePrefs=[NSDictionary dictionaryWithContentsOfFile:prefPath];
    Check([activePrefs[@"LiquidGlassTabBarHighlightsEnabled"] isEqual:@NO] && CFGetTypeID((__bridge CFTypeRef)activePrefs[@"LiquidGlassTabBarHighlightsEnabled"])==CFBooleanGetTypeID(),@"当前账号默认关闭官方高光且保持布尔类型");
    Check([activePrefs[@"unrelated"] isEqual:@"keep"],@"保留其他本地偏好");
    NSArray *activeAccounts=XGlassInspect(root)[@"accounts"];
    Check([activeAccounts[0][@"highlightsReady"] boolValue] && [activeAccounts[0][@"configurationReady"] boolValue] && ![activeAccounts[0][@"highlightsEnabled"] boolValue],@"默认关闭官方高光但入口和全部玻璃灰度均已就绪");
    NSMutableDictionary *manuallyEnabled=[activePrefs mutableCopy];manuallyEnabled[@"LiquidGlassTabBarHighlightsEnabled"]=@YES;[manuallyEnabled writeToFile:prefPath atomically:YES];
    NSData *manuallyEnabledData=[NSData dataWithContentsOfFile:prefPath];
    Check([XGlassInspect(root)[@"accounts"][0][@"highlightsEnabled"] boolValue],@"用户可在 X 设置打开官方高光");
    Check([XGlassSetEnabled(root,@"account_A-12345",YES)[@"ok"] boolValue] && [manuallyEnabledData isEqual:[NSData dataWithContentsOfFile:prefPath]],@"补齐及重复开启不撤销用户已打开的官方高光");
    NSMutableDictionary *userPrefs=[activePrefs mutableCopy];userPrefs[@"LiquidGlassTabBarHighlightsEnabled"]=@NO;[userPrefs writeToFile:prefPath atomically:YES];
    NSData *userPrefsData=[NSData dataWithContentsOfFile:prefPath],*completeArchive=[NSData dataWithContentsOfFile:a];
    NSDictionary *userOff=XGlassInspect(root)[@"accounts"][0];
    Check([userOff[@"enabled"] boolValue] && [userOff[@"configurationReady"] boolValue] && [userOff[@"highlightsReady"] boolValue] && [userOff[@"localSettingsReady"] boolValue] && ![userOff[@"highlightsEnabled"] boolValue],@"官方高光关闭不导致玻璃关闭或误报待补齐");
    Check([userPrefsData isEqual:[NSData dataWithContentsOfFile:prefPath]] && [completeArchive isEqual:[NSData dataWithContentsOfFile:a]],@"检测用户偏好关闭仅仅读取");
    Check([XGlassSetEnabled(root,@"account_A-12345",YES)[@"ok"] boolValue],@"已配置账号重复开启仍成功");
    Check([userPrefsData isEqual:[NSData dataWithContentsOfFile:prefPath]] && [completeArchive isEqual:[NSData dataWithContentsOfFile:a]],@"重复开启保留用户关闭高光及目标文件字节");
    [WithValues(completeArchive,nil,@{XGlassQuickComposerKey:@NO,XGlassNoHighlightsKey:@NO}) writeToFile:a atomically:YES];
    Check(![XGlassInspect(root)[@"accounts"][0][@"configurationReady"] boolValue],@"缺少扩展项或官方入口时可提示补齐");
    Check([XGlassSetEnabled(root,@"account_A-12345",YES)[@"ok"] boolValue],@"补齐缺少的扩展和官方入口");
    Check([[NSDictionary dictionaryWithContentsOfFile:prefPath][@"LiquidGlassTabBarHighlightsEnabled"] isEqual:@NO] && [XGlassInspect(root)[@"accounts"][0][@"configurationReady"] boolValue],@"补齐保留用户关闭高光");
    [userPrefs removeObjectForKey:@"LiquidGlassTabBarHighlightsEnabled"];[userPrefs writeToFile:prefPath atomically:YES];
    Check(![XGlassInspect(root)[@"accounts"][0][@"localSettingsReady"] boolValue],@"缺失本地偏好与明确关闭高光区分");
    Check([XGlassSetEnabled(root,@"account_A-12345",YES)[@"ok"] boolValue] && [XGlassInspect(root)[@"accounts"][0][@"localSettingsReady"] boolValue],@"本地偏好缺失时允许同步并初始化");
    Check([[NSDictionary dictionaryWithContentsOfFile:prefPath][@"LiquidGlassTabBarHighlightsEnabled"] isEqual:@NO],@"本地偏好缺失时默认关闭官方高光");
    Check([XGlassSetEnabled(root,@"account_A-12345",NO)[@"ok"] boolValue],@"关闭液态玻璃");
    raw=RawOverrides([NSData dataWithContentsOfFile:a]);
    Check([raw[XGlassMainKey] isEqual:@NO] && !raw[XGlassSecondKey] && !raw[XGlassNoHighlightsKey] && !raw[XGlassHighlightsSettingKey],@"关闭主开关并还原兼容字符串及高光原始覆盖");
    Check([[NSDictionary dictionaryWithContentsOfFile:prefPath][@"LiquidGlassTabBarHighlightsEnabled"] isEqual:@NO],@"关闭时恢复原始本地 false");
    for(NSString *key in extensionKeys)Check(!raw[key],@"关闭删除原本不存在的扩展覆盖");
    Check([XGlassSetEnabled(root,@"account_A-12345",YES)[@"ok"] boolValue],@"关闭后可再次开启八项配置");
    Check([[NSDictionary dictionaryWithContentsOfFile:prefPath][@"LiquidGlassTabBarHighlightsEnabled"] isEqual:@NO],@"明确关闭后重新开启仍默认关闭官方高光");
    NSString *aliasRoot=[root hasPrefix:@"/var/"]?[@"/private" stringByAppendingString:root]:root;
    Check(![aliasRoot isEqual:aliasRoot.stringByStandardizingPath],@"回归夹具具有真实的 Foundation 路径别名");
    setenv("X_GLASS_FIXTURE",aliasRoot.UTF8String,1);
    NSDictionary *aliasState=XGlassInspect(aliasRoot);
    Check([aliasState[@"ok"] boolValue] && [aliasState[@"accounts"] count]==2,@"合法 /private/var 别名可识别 X 账号");
    Check([XGlassRestoreOriginal(aliasRoot,@"account_A-12345")[@"ok"] boolValue],@"跨路径别名可恢复已有原始备份");
    setenv("X_GLASS_FIXTURE",root.UTF8String,1);
    Check([XGlassRestoreOriginal(root,@"account_A-12345")[@"ok"] boolValue],@"账号可恢复");
    Check(![[NSDictionary dictionaryWithContentsOfFile:prefPath][@"T1LiquidGlassRedesignPersistedGate"] boolValue],@"恢复原始启动缓存");
    Check([[NSDictionary dictionaryWithContentsOfFile:prefPath][@"LiquidGlassTabBarHighlightsEnabled"] isEqual:@NO],@"恢复原始本地高亮设置");
    NSData *inactivePreferences=[NSData dataWithContentsOfFile:prefPath];
    Check([XGlassSetEnabled(root,@"account_B-98765",YES)[@"ok"] boolValue],@"可预先配置未登录账号");
    Check(![[NSDictionary dictionaryWithContentsOfFile:prefPath][@"T1LiquidGlassRedesignPersistedGate"] boolValue],@"未登录账号不改变当前全局缓存");
    Check([inactivePreferences isEqual:[NSData dataWithContentsOfFile:prefPath]],@"预设其他账号不重编码偏好文件");
    NSString *bBaseline=BaselinePath(root,@"account_B-98765");
    Check(![NSDictionary dictionaryWithContentsOfFile:bBaseline][@"highlightsPreferenceCaptured"],@"预设账号不提前捕获当前账号的高亮偏好基线");
    Check([XGlassSetEnabled(root,@"account_B-98765",NO)[@"ok"] boolValue] && [XGlassRestoreOriginal(root,@"account_B-98765")[@"ok"] boolValue],@"未登录账号可关闭及恢复");
    Check([inactivePreferences isEqual:[NSData dataWithContentsOfFile:prefPath]],@"关闭及恢复其他账号仍不改全局偏好");
    NSMutableDictionary *switched=[[NSDictionary dictionaryWithContentsOfFile:prefPath] mutableCopy];
    switched[@"currentAccountID"]=@"account_B-98765";switched[@"LiquidGlassTabBarHighlightsEnabled"]=@YES;[switched writeToFile:prefPath atomically:YES];
    Check([XGlassSetEnabled(root,@"account_B-98765",YES)[@"ok"] boolValue],@"切换后为当前账号捕获本地偏好");
    Check([[NSDictionary dictionaryWithContentsOfFile:bBaseline][@"highlightsPreferenceValue"] isEqual:@YES],@"捕获切换后的真实值，不使用预设时的 false");
    Check([XGlassSetEnabled(root,@"account_B-98765",NO)[@"ok"] boolValue],@"关闭已切换账号");
    Check([[NSDictionary dictionaryWithContentsOfFile:prefPath][@"LiquidGlassTabBarHighlightsEnabled"] isEqual:@YES],@"关闭保留首次操作时原有的 true");
    switched=[[NSDictionary dictionaryWithContentsOfFile:prefPath] mutableCopy];switched[@"currentAccountID"]=@"account_A-12345";switched[@"LiquidGlassTabBarHighlightsEnabled"]=@NO;[switched writeToFile:prefPath atomically:YES];
    NSData *before=[NSData dataWithContentsOfFile:a];prefOriginal=[NSData dataWithContentsOfFile:prefPath];
    setenv("X_GLASS_FAIL_WRITE_SUFFIX",".plist",1);
    Check(![XGlassSetEnabled(root,@"account_A-12345",YES)[@"ok"] boolValue],@"模拟偏好写入失败");
    Check([before isEqual:[NSData dataWithContentsOfFile:a]] && [prefOriginal isEqual:[NSData dataWithContentsOfFile:prefPath]],@"双文件失败回滚");
    unsetenv("X_GLASS_FAIL_WRITE_SUFFIX");
    setenv("X_GLASS_PARTIAL_WRITE_SUFFIX",".plist",1);
    Check(![XGlassSetEnabled(root,@"account_A-12345",YES)[@"ok"] boolValue],@"模拟本地高亮所在偏好文件部分写入失败");
    Check([before isEqual:[NSData dataWithContentsOfFile:a]] && [prefOriginal isEqual:[NSData dataWithContentsOfFile:prefPath]],@"部分写入失败后回滚完整账号文件与本地偏好");
    unsetenv("X_GLASS_PARTIAL_WRITE_SUFFIX");
    NSMutableDictionary *unsupported=[[NSDictionary dictionaryWithContentsOfFile:prefPath] mutableCopy];
    unsupported[@"previousApplicationVersion"]=@"12.54";[unsupported writeToFile:prefPath atomically:YES];
    Check([XGlassSetEnabled(root,@"account_A-12345",YES)[@"ok"] boolValue],@"新版本归档兼容时允许开启");
    Check([[XFeatureArchive stateFromData:[NSData dataWithContentsOfFile:a] error:&error][@"enabled"] boolValue],@"新版本灰度归档已开启");
    NSString *aBaseline=BaselinePath(root,@"account_A-12345");
    NSMutableDictionary *legacyRecord=[[NSDictionary dictionaryWithContentsOfFile:aBaseline] mutableCopy];
    NSData *oldMainBaseline=legacyRecord[@"archive"];
    for(NSString *key in @[@"highlightsArchive",@"highlightsPreferenceCaptured",@"highlightsPreferenceExisted",@"highlightsPreferenceValue"])[legacyRecord removeObjectForKey:key];
    NSData *currentHighBaseline=WithValues([NSData dataWithContentsOfFile:a],nil,@{XGlassNoHighlightsKey:@YES,XGlassHighlightsSettingKey:@NO});
    [currentHighBaseline writeToFile:a atomically:YES];
    NSMutableDictionary *currentPrefs=[[NSDictionary dictionaryWithContentsOfFile:prefPath] mutableCopy];currentPrefs[@"LiquidGlassTabBarHighlightsEnabled"]=@NO;[currentPrefs writeToFile:prefPath atomically:YES];
    [legacyRecord writeToFile:aBaseline atomically:YES];
    NSData *legacyRecordData=[NSData dataWithContentsOfFile:aBaseline],*legacyPrefs=[NSData dataWithContentsOfFile:prefPath];
    Check([XGlassInspect(root)[@"ok"] boolValue],@"旧版备份仍可读取");
    Check([legacyRecordData isEqual:[NSData dataWithContentsOfFile:aBaseline]] && [legacyPrefs isEqual:[NSData dataWithContentsOfFile:prefPath]] && [currentHighBaseline isEqual:[NSData dataWithContentsOfFile:a]],@"旧备份检测不补写任何文件");
    Check([XGlassSetEnabled(root,@"account_A-12345",YES)[@"ok"] boolValue],@"首次手动开启补全旧备份");
    NSDictionary *migrated=[NSDictionary dictionaryWithContentsOfFile:aBaseline];
    Check([migrated[@"archive"] isEqual:oldMainBaseline] && [migrated[@"highlightsArchive"] isEqual:currentHighBaseline],@"保留原有两项基线并单独保存新增项原始归档");
    Check([migrated[@"highlightsPreferenceValue"] isEqual:@NO],@"旧版基线补存本地高亮原始 false");
    Check([XGlassSetEnabled(root,@"account_A-12345",NO)[@"ok"] boolValue],@"关闭兼容已迁移的旧备份");
    raw=RawOverrides([NSData dataWithContentsOfFile:a]);
    Check([raw[XGlassNoHighlightsKey] isEqual:@YES] && [raw[XGlassHighlightsSettingKey] isEqual:@NO] && [raw[XGlassMainKey] isEqual:@NO] && !raw[XGlassSecondKey],@"关闭分别还原新旧两批字段");
    Check([XGlassRestoreOriginal(root,@"account_A-12345")[@"ok"] boolValue],@"恢复兼容已迁移的旧备份");
    raw=RawOverrides([NSData dataWithContentsOfFile:a]);
    Check(!raw[XGlassMainKey] && [raw[XGlassNoHighlightsKey] isEqual:@YES],@"恢复保持旧总开关缺省与新增项原始值");
    NSData *manualHighlights=WithValues([NSData dataWithContentsOfFile:a],nil,@{XGlassNoHighlightsKey:@NO,XGlassHighlightsSettingKey:@YES});
    [manualHighlights writeToFile:a atomically:YES];
    currentPrefs=[[NSDictionary dictionaryWithContentsOfFile:prefPath] mutableCopy];currentPrefs[@"LiquidGlassTabBarHighlightsEnabled"]=@YES;[currentPrefs writeToFile:prefPath atomically:YES];
    [legacyRecord writeToFile:aBaseline atomically:YES];
    Check([XGlassRestoreOriginal(root,@"account_A-12345")[@"ok"] boolValue],@"旧版备份可直接恢复而无需先开启");
    raw=RawOverrides([NSData dataWithContentsOfFile:a]);
    Check([raw[XGlassNoHighlightsKey] isEqual:@NO] && [raw[XGlassHighlightsSettingKey] isEqual:@YES] && [[NSDictionary dictionaryWithContentsOfFile:prefPath][@"LiquidGlassTabBarHighlightsEnabled"] isEqual:@YES],@"直接恢复不撤销旧版从未管理过的手动高亮配置");
    // 模拟只管理四项的已发布版本，扩展基线必须来自本次迁移前的配置。
    NSMutableDictionary *fourKeyRecord=[[NSDictionary dictionaryWithContentsOfFile:aBaseline] mutableCopy];
    [fourKeyRecord removeObjectForKey:@"extensionsArchive"];
    NSData *oldHighlightBaseline=fourKeyRecord[@"highlightsArchive"];
    [fourKeyRecord writeToFile:aBaseline atomically:YES];
    NSData *fourKeyRecordData=[NSData dataWithContentsOfFile:aBaseline];
    NSData *currentExtensionBaseline=WithValues([NSData dataWithContentsOfFile:a],nil,@{XGlassQuickComposerKey:@NO,XGlassPostZoomKey:@YES,XGlassJetfuelKey:@NO});
    [currentExtensionBaseline writeToFile:a atomically:YES];
    Check([XGlassInspect(root)[@"ok"] boolValue] && [fourKeyRecordData isEqual:[NSData dataWithContentsOfFile:aBaseline]],@"旧四项备份检测不自动迁移");
    Check([XGlassSetEnabled(root,@"account_A-12345",YES)[@"ok"] boolValue],@"升级四项配置时补齐扩展基线");
    NSDictionary *extendedRecord=[NSDictionary dictionaryWithContentsOfFile:aBaseline];
    Check([extendedRecord[@"archive"] isEqual:oldMainBaseline] && [extendedRecord[@"highlightsArchive"] isEqual:oldHighlightBaseline] && [extendedRecord[@"extensionsArchive"] isEqual:currentExtensionBaseline],@"迁移保持旧两批基线并保存第三批首次原值");
    [WithValues([NSData dataWithContentsOfFile:a],nil,@{@"after.upgrade":@"preserve"}) writeToFile:a atomically:YES];
    Check([XGlassRestoreOriginal(root,@"account_A-12345")[@"ok"] boolValue],@"升级后按批次恢复八项");
    raw=RawOverrides([NSData dataWithContentsOfFile:a]);
    for(NSString *key in extensionKeys)Check([raw[key] isEqual:RawOverrides(currentExtensionBaseline)[key]] || (!raw[key]&&!RawOverrides(currentExtensionBaseline)[key]),@"升级恢复保留各扩展原始存在及布尔状态");
    Check([raw[@"after.upgrade"] isEqual:@"preserve"],@"升级恢复保留后续其他字段");
    // 用户直接恢复旧备份时，未管理过的扩展也保持不变。
    [fourKeyRecord writeToFile:aBaseline atomically:YES];
    [currentExtensionBaseline writeToFile:a atomically:YES];
    Check([XGlassRestoreOriginal(root,@"account_A-12345")[@"ok"] boolValue],@"旧四项备份可直接恢复");
    raw=RawOverrides([NSData dataWithContentsOfFile:a]);
    for(NSString *key in extensionKeys)Check([raw[key] isEqual:RawOverrides(currentExtensionBaseline)[key]] || (!raw[key]&&!RawOverrides(currentExtensionBaseline)[key]),@"直接恢复不撤销工具此前未管理的扩展");
    NSString *c=[directory stringByAppendingPathComponent:@"app.featureswitches.4.account_C-76543"];
    [Fixture(@"account_C-76543",NO) writeToFile:c atomically:YES];
    currentPrefs=[[NSDictionary dictionaryWithContentsOfFile:prefPath] mutableCopy];currentPrefs[@"currentAccountID"]=@"account_C-76543";[currentPrefs removeObjectForKey:@"LiquidGlassTabBarHighlightsEnabled"];[currentPrefs removeObjectForKey:@"T1LiquidGlassRedesignPersistedGate"];[currentPrefs writeToFile:prefPath atomically:YES];
    Check([XGlassSetEnabled(root,@"account_C-76543",YES)[@"ok"] boolValue],@"本地偏好原本不存在时可开启");
    Check([[NSDictionary dictionaryWithContentsOfFile:prefPath][@"LiquidGlassTabBarHighlightsEnabled"] isEqual:@NO],@"新增本地布尔高光键默认为 false");
    Check([XGlassRestoreOriginal(root,@"account_C-76543")[@"ok"] boolValue],@"恢复原本不存在的本地偏好");
    Check(![NSDictionary dictionaryWithContentsOfFile:prefPath][@"LiquidGlassTabBarHighlightsEnabled"] && ![NSDictionary dictionaryWithContentsOfFile:prefPath][@"T1LiquidGlassRedesignPersistedGate"],@"恢复删除工具新增的两个本地键");
    currentPrefs=[[NSDictionary dictionaryWithContentsOfFile:prefPath] mutableCopy];currentPrefs[@"currentAccountID"]=@"account_A-12345";currentPrefs[@"LiquidGlassTabBarHighlightsEnabled"]=@"true";[currentPrefs writeToFile:prefPath atomically:YES];
    NSData *invalidPreferences=[NSData dataWithContentsOfFile:prefPath],*unchangedArchive=[NSData dataWithContentsOfFile:a];
    Check(![XGlassSetEnabled(root,@"account_A-12345",YES)[@"ok"] boolValue],@"拒绝字符串型本地高亮设置");
    Check([invalidPreferences isEqual:[NSData dataWithContentsOfFile:prefPath]] && [unchangedArchive isEqual:[NSData dataWithContentsOfFile:a]],@"类型异常时不写任一目标文件");
    currentPrefs[@"LiquidGlassTabBarHighlightsEnabled"]=@YES;[currentPrefs writeToFile:prefPath atomically:YES];
    NSData *validBaseline=[NSData dataWithContentsOfFile:aBaseline],*validPreferences=[NSData dataWithContentsOfFile:prefPath];
    NSData *corrupt=[@"corrupt backup" dataUsingEncoding:NSUTF8StringEncoding];[corrupt writeToFile:aBaseline atomically:YES];
    Check(![XGlassSetEnabled(root,@"account_A-12345",YES)[@"ok"] boolValue],@"备份损坏时停止而不覆盖原记录");
    Check([corrupt isEqual:[NSData dataWithContentsOfFile:aBaseline]] && [validPreferences isEqual:[NSData dataWithContentsOfFile:prefPath]] && [unchangedArchive isEqual:[NSData dataWithContentsOfFile:a]],@"损坏备份与目标文件均保持原样");
    [validBaseline writeToFile:aBaseline atomically:YES];
    NSMutableDictionary *badExtensionRecord=[[NSDictionary dictionaryWithContentsOfFile:aBaseline] mutableCopy];
    badExtensionRecord[@"extensionsArchive"]=Fixture(@"another-12345",NO);[badExtensionRecord writeToFile:aBaseline atomically:YES];
    Check(![XGlassSetEnabled(root,@"account_A-12345",YES)[@"ok"] boolValue],@"跨账号扩展基线阻止修改");
    Check([validPreferences isEqual:[NSData dataWithContentsOfFile:prefPath]] && [unchangedArchive isEqual:[NSData dataWithContentsOfFile:a]],@"扩展基线错误时账号文件及偏好不变");
    badExtensionRecord[@"extensionsArchive"]=@"invalid";[badExtensionRecord writeToFile:aBaseline atomically:YES];
    Check(![XGlassSetEnabled(root,@"account_A-12345",YES)[@"ok"] boolValue],@"拒绝非数据型扩展基线");
    [validBaseline writeToFile:aBaseline atomically:YES];
    Check([original isEqual:[NSData dataWithContentsOfFile:userBackup]],@"保留用户已有的 se2highlightbak 原始备份");
    Check(![XGlassSetEnabled(root,@"../other",YES)[@"ok"] boolValue],@"拒绝路径型账号");
    for(NSString *invalid in @[
        @"/private/var/mobile/Containers/Data/Application/not-a-uuid",
        @"/private/var/mobile/Containers/Data/Application/12345678-1234-4234-8234-123456789ABC/../other",
        @"/private/var/mobile/Containers/Data/Application/12345678-1234-4234-8234-123456789ABC/Documents",
        @"/tmp/12345678-1234-4234-8234-123456789ABC"
    ])Check([XGlassInspect(invalid)[@"message"] isEqual:@"X 数据容器路径无效"],@"继续拒绝容器外路径与路径跳转");
    [fs removeItemAtPath:root error:NULL];
    if(argc==2){NSData *real=[NSData dataWithContentsOfFile:[NSString stringWithUTF8String:argv[1]]];Check([XFeatureArchive patchData:real enabled:YES error:&error]!=nil,@"真实归档结构交叉检查");}
    printf("XFileTests: %lu checks passed (eight switches / official highlights / user preference / three backup generations / paired rollback)\n",(unsigned long)checkCount);
}return 0;}
