#import <Foundation/Foundation.h>
#import "JDGlassStore.h"
#import <sys/stat.h>

static NSUInteger checks=0;
static void Check(BOOL condition,NSString *message) {
    if(!condition){fprintf(stderr,"FAIL: %s\n",message.UTF8String);exit(1);}checks++;
}
static NSArray *Paths(void) {
    return @[@"Library/Caches/JDUCTheme/JDThemeAssistant_currentCustomThemeInfo.plist",
             @"Library/Caches/JDMobileConfig/JDMobileConfigFile.plist",
             @"Library/Preferences/com.360buy.jdmobile.plist"];
}
static void Write(NSString *root,NSUInteger index,NSDictionary *file) {
    NSString *path=[root stringByAppendingPathComponent:Paths()[index]];
    [NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
    Check([file writeToFile:path atomically:YES],@"写入测试配置");
}
static NSMutableDictionary *Read(NSString *root,NSUInteger index) {
    NSData *data=[NSData dataWithContentsOfFile:[root stringByAppendingPathComponent:Paths()[index]]];
    return [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListMutableContainers format:NULL error:NULL];
}
static NSArray *Bytes(NSString *root) {
    NSMutableArray *raw=[NSMutableArray array];
    for(NSString *path in Paths())[raw addObject:[NSData dataWithContentsOfFile:[root stringByAppendingPathComponent:path]]];return raw;
}
int main(void) { @autoreleasepool {
    NSString *base=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSString *root=[base stringByAppendingPathComponent:@"JD"],*backups=[base stringByAppendingPathComponent:@"Backups"];
    setenv("JD_GLASS_FIXTURE",root.UTF8String,1);setenv("JD_GLASS_BACKUP_ROOT",backups.UTF8String,1);
    Write(root,0,@{@"result":@{@"navType":@0,@"navStyle":@0,@"nextNavType":@0,@"nextNavStyle":@0,@"skinId":@"custom",@"other":@7},@"success":@YES});
    Write(root,1,@{@"GlassEffectAdapter":@{},@"JDTabBar":@{@"StartSwitch2026":@{@"value":@"1"}},@"Other":@{@"preserve":@YES}});
    Write(root,2,@{@"com.jd.kll.appVersion":@"16.2.0",@"otherPreference":@"original",@"JDTabBar_theme_nextNavType":@{@"nextNavType":@0,@"nextNavStyle":@0,@"other":@9}});
    NSDictionary *snapshot=JDGlassInspect(root);
    Check([snapshot[@"ok"] boolValue]&&![snapshot[@"enabled"] boolValue],@"识别初始状态");
    Check([JDGlassSetEnabled(root,YES)[@"ok"] boolValue],@"开启成功");
    NSArray *files=@[Read(root,0),Read(root,1),Read(root,2)];
    Check([files[0][@"result"][@"navType"] isKindOfClass:NSNumber.class]&&[files[0][@"result"][@"navType"] intValue]==1,@"主题采用数字类型");
    Check([files[0][@"result"][@"navStyle"] intValue]==0,@"玻璃胶囊样式为零");
    Check([files[1][@"GlassEffectAdapter"][@"Switch"][@"enable"] isKindOfClass:NSString.class]&&[files[1][@"GlassEffectAdapter"][@"Switch"][@"enable"] isEqual:@"1"],@"灰度必须是字符串");
    Check([files[1][@"JDTabBar"][@"AINavStartVersion"][@"value"] isEqual:@"16.2.0"],@"启动比较使用当前 App 版本");
    Check([files[2][@"JDTabBar_theme_nextNavType"][@"nextNavType"] intValue]==1,@"同步启动偏好");
    Check([files[0][@"result"][@"skinId"] isEqual:@"custom"]&&[files[1][@"Other"][@"preserve"] boolValue]&&[files[2][@"otherPreference"] isEqual:@"original"],@"保留其他字段");
    Check([JDGlassInspect(root)[@"enabled"] boolValue]&&[JDGlassInspect(root)[@"canRestore"] boolValue],@"开启状态与备份可读");
    NSString *configPath=[root stringByAppendingPathComponent:Paths()[1]],*configDir=configPath.stringByDeletingLastPathComponent;
    struct stat locked;Check(lstat(configPath.fileSystemRepresentation,&locked)==0&&(locked.st_flags&UF_IMMUTABLE),@"灰度文件已锁定");
    Check(lstat(configDir.fileSystemRepresentation,&locked)==0&&(locked.st_flags&UF_IMMUTABLE),@"灰度目录已锁定");
    Check(![@"overwrite" writeToFile:configPath atomically:YES encoding:NSUTF8StringEncoding error:NULL],@"锁定后不能覆盖灰度文件");
    Check(![NSFileManager.defaultManager removeItemAtPath:configPath error:NULL],@"锁定后不能删除灰度文件");
    Check(chflags(configDir.fileSystemRepresentation,locked.st_flags&~UF_IMMUTABLE)==0,@"测试解开目录");
    Check(lstat(configPath.fileSystemRepresentation,&locked)==0&&chflags(configPath.fileSystemRepresentation,locked.st_flags&~UF_IMMUTABLE)==0,@"测试解开文件");
    NSMutableDictionary *theme=Read(root,0);theme[@"result"][@"serverAdded"]=@"later";Write(root,0,theme);
    NSMutableDictionary *config=Read(root,1);config[@"JDTabBar"][@"newServerFlag"]=@{@"value":@"later"};Write(root,1,config);
    NSMutableDictionary *prefs=Read(root,2);prefs[@"otherPreference"]=@"later";Write(root,2,prefs);
    Check([JDGlassRestoreOriginal(root)[@"ok"] boolValue],@"恢复原始设置");
    theme=Read(root,0);config=Read(root,1);prefs=Read(root,2);
    Check([theme[@"result"][@"navType"] intValue]==0&&[theme[@"result"][@"serverAdded"] isEqual:@"later"],@"恢复主题并保留后续字段");
    Check([config[@"GlassEffectAdapter"] count]==0&&config[@"JDTabBar"][@"AINavStartVersion"]==nil&&config[@"JDTabBar"][@"newServerFlag"]!=nil,@"恢复原始缺省结构并保留新灰度");
    Check([prefs[@"otherPreference"] isEqual:@"later"]&&[prefs[@"JDTabBar_theme_nextNavType"][@"other"] intValue]==9,@"恢复保留其他偏好");
    for(NSString *suffix in @[@"JDMobileConfigFile.plist",@"com.360buy.jdmobile.plist"]) {
        NSArray *before=Bytes(root);setenv("JD_GLASS_FAIL_WRITE_SUFFIX",suffix.UTF8String,1);
        Check(![JDGlassSetEnabled(root,YES)[@"ok"] boolValue],@"失败写入返回错误");
        Check([Bytes(root) isEqual:before],@"第二或第三文件失败时全部回滚");unsetenv("JD_GLASS_FAIL_WRITE_SUFFIX");
    }
    Check([JDGlassSetEnabled(root,YES)[@"ok"] boolValue]&&[JDGlassSetEnabled(root,NO)[@"ok"] boolValue],@"开关往返");
    struct stat unlocked;Check(lstat(configPath.fileSystemRepresentation,&unlocked)==0&&!(unlocked.st_flags&UF_IMMUTABLE),@"关闭后灰度文件可写");
    Check(lstat(configDir.fileSystemRepresentation,&unlocked)==0&&!(unlocked.st_flags&UF_IMMUTABLE),@"关闭后灰度目录可写");
    config=Read(root,1);Check([config[@"GlassEffectAdapter"][@"Switch"][@"enable"] isEqual:@"0"]&&[config[@"JDTabBar"][@"AINavStartVersion"][@"value"] isEqual:@"0.0.0"],@"关闭取消玻璃与启动强制");
    prefs=Read(root,2);prefs[@"com.jd.kll.appVersion"]=@"16.3.0";Write(root,2,prefs);
    Check([JDGlassSetEnabled(root,YES)[@"ok"] boolValue],@"新版本结构兼容时允许开启");
    Check([Read(root,1)[@"JDTabBar"][@"AINavStartVersion"][@"value"] isEqual:@"16.3.0"],@"启动灰度写入用户分区中的新版号");
    Check([JDGlassInspect(root)[@"enabled"] boolValue],@"新版号与启动配置一致");
    Check([JDGlassSetEnabled(root,NO)[@"ok"] boolValue],@"新版本关闭并解锁");
    prefs=Read(root,2);prefs[@"com.jd.kll.appVersion"]=@"not-a-version";prefs[@"JDFireHistoryVersionKey"]=@" 16.4.1 \n";Write(root,2,prefs);
    Check([JDGlassSetEnabled(root,YES)[@"ok"] boolValue],@"无效首选值时使用有效备用版本");
    Check([Read(root,1)[@"JDTabBar"][@"AINavStartVersion"][@"value"] isEqual:@"16.4.1"],@"备用版本清理首尾空白后写入");
    Check([JDGlassSetEnabled(root,NO)[@"ok"] boolValue],@"备用版本关闭并解锁");
    prefs=Read(root,2);[prefs removeObjectForKey:@"JDFireHistoryVersionKey"];prefs[@"com.jd.kll.appVersion"]=@"16..4";Write(root,2,prefs);
    NSArray *before=Bytes(root);
    Check(![JDGlassSetEnabled(root,YES)[@"ok"] boolValue]&&[Bytes(root) isEqual:before],@"版本缺失或格式无效时不把未知值写入灰度");
    Check(![JDGlassInspect(root)[@"versionReadable"] boolValue]&&[JDGlassInspect(root)[@"version"] isEqual:@"未知"],@"无法读取版本时可检测并明确报告");
    Check([JDGlassRestoreOriginal(root)[@"ok"] boolValue],@"升级后仍可恢复");
    Check(![JDGlassInspect([root stringByAppendingPathComponent:@"../JD"])[@"ok"] boolValue],@"拒绝跳转路径");
    Check(![JDGlassInspect([root stringByAppendingPathComponent:@"Library"])[@"ok"] boolValue],@"拒绝容器子目录");
    NSString *external=[base stringByAppendingPathComponent:@"external.plist"];
    [NSFileManager.defaultManager moveItemAtPath:configPath toPath:external error:NULL];
    [NSFileManager.defaultManager createSymbolicLinkAtPath:configPath withDestinationPath:external error:NULL];
    NSData *externalBefore=[NSData dataWithContentsOfFile:external];
    Check(![JDGlassSetEnabled(root,YES)[@"ok"] boolValue]&&[[NSData dataWithContentsOfFile:external] isEqual:externalBefore],@"拒绝符号链接");
    [NSFileManager.defaultManager removeItemAtPath:configPath error:NULL];
    [@"invalid plist" writeToFile:configPath atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    Check(![JDGlassInspect(root)[@"ok"] boolValue],@"拒绝损坏缓存");
    [NSFileManager.defaultManager removeItemAtPath:base error:NULL];
    printf("JD file tests: %lu checks passed\n",(unsigned long)checks);
}return 0;}
