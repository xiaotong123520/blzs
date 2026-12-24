#import <Foundation/Foundation.h>
#import "WeiboGlassStore.h"
#import <sys/stat.h>

static NSUInteger checks=0;
static void Check(BOOL condition,NSString *message) {
    if(!condition){fprintf(stderr,"FAIL: %s\n",message.UTF8String);exit(1);}checks++;
}
static NSString *Prefs=@"Library/Preferences";
static void Write(NSString *root,NSString *name,NSDictionary *file) {
    NSString *path=[[root stringByAppendingPathComponent:Prefs] stringByAppendingPathComponent:name];
    [NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
    Check([file writeToFile:path atomically:YES],@"写入测试配置");
}
static NSMutableDictionary *Read(NSString *root,NSString *name) {
    NSData *data=[NSData dataWithContentsOfFile:[[root stringByAppendingPathComponent:Prefs] stringByAppendingPathComponent:name]];
    return [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListMutableContainers format:NULL error:NULL];
}
static BOOL Locked(NSString *path) { struct stat st;return lstat(path.fileSystemRepresentation,&st)==0&&(st.st_flags&UF_IMMUTABLE); }
int main(void) { @autoreleasepool {
    NSString *base=[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSString *root=[base stringByAppendingPathComponent:@"Weibo"],*backups=[base stringByAppendingPathComponent:@"Backups"];
    setenv("WB_GLASS_FIXTURE",root.UTF8String,1);setenv("WB_GLASS_BACKUP_ROOT",backups.UTF8String,1);
    Write(root,@"WBAB2GlobalConfiguration.plist",@{@"WBAB2ServerABDictionaryConfiguration":@{@"other":@"keep"},@"outside":@1});
    Write(root,@"10001_WBAB2Configuration.plist",@{@"WBAB2ServerABDictionaryConfiguration":@{@"p_current_liquidGlass_tab_enable":@"false",@"other":@7}});
    Write(root,@"com.sina.weibo.plist",@{@"appVersion":@"15.8.0",@"other":@"pref",
        @"com.mobileconfig.alchemy.session-user-10001":@{@"datas":[@[@{@"name":@"p_current_liquidGlass_tab_enable",@"values":@NO,@"extra":@"stay"}] mutableCopy]}});
    NSDictionary *snapshot=WeiboGlassInspect(root);
    Check([snapshot[@"ok"] boolValue]&&![snapshot[@"enabled"] boolValue]&&[snapshot[@"accounts"] intValue]==1,@"识别初始状态");
    Check([snapshot[@"version"] isEqual:@"15.8.0"],@"读取微博版本");
    Check([WeiboGlassSetEnabled(root,YES)[@"ok"] boolValue],@"开启成功");
    NSDictionary *global=Read(root,@"WBAB2GlobalConfiguration.plist")[@"WBAB2ServerABDictionaryConfiguration"];
    NSDictionary *account=Read(root,@"10001_WBAB2Configuration.plist")[@"WBAB2ServerABDictionaryConfiguration"];
    Check([global[@"p_current_liquidGlass_tab_enable"] isEqual:@"true"]&&[global[@"p_feed_detail_dyna_bottom_bar_glass_search_enable"] isEqual:@"true"]&&[global[@"p_enable_feed_detail_glass_height"] isEqual:@"true"],@"三个实验写为字符串");
    Check([global[@"other"] isEqual:@"keep"]&&[account[@"other"] isEqual:@7]&&[Read(root,@"com.sina.weibo.plist")[@"other"] isEqual:@"pref"],@"保留其他字段");
    NSDictionary *alchemy=Read(root,@"com.sina.weibo.plist")[@"com.mobileconfig.alchemy.session-user-10001"][@"datas"][0];
    Check([alchemy[@"values"] boolValue]&&[alchemy[@"extra"] isEqual:@"stay"],@"同步已有 Alchemy 条目");
    NSString *globalPath=[[root stringByAppendingPathComponent:Prefs] stringByAppendingPathComponent:@"WBAB2GlobalConfiguration.plist"];
    Check(Locked(globalPath),@"实验文件已锁定");
    Check(![@"x" writeToFile:globalPath atomically:YES encoding:NSUTF8StringEncoding error:NULL],@"锁定后不能覆盖");
    struct stat st;Check(lstat(globalPath.fileSystemRepresentation,&st)==0&&chflags(globalPath.fileSystemRepresentation,st.st_flags&~UF_IMMUTABLE)==0,@"测试解开锁定");
    NSMutableDictionary *edited=Read(root,@"WBAB2GlobalConfiguration.plist");
    edited[@"WBAB2ServerABDictionaryConfiguration"][@"serverLater"]=@"kept";Write(root,@"WBAB2GlobalConfiguration.plist",edited);
    Check([WeiboGlassRestoreOriginal(root)[@"ok"] boolValue],@"恢复原始设置");
    global=Read(root,@"WBAB2GlobalConfiguration.plist")[@"WBAB2ServerABDictionaryConfiguration"];
    account=Read(root,@"10001_WBAB2Configuration.plist")[@"WBAB2ServerABDictionaryConfiguration"];
    alchemy=Read(root,@"com.sina.weibo.plist")[@"com.mobileconfig.alchemy.session-user-10001"][@"datas"][0];
    Check(global[@"p_current_liquidGlass_tab_enable"]==nil&&[global[@"serverLater"] isEqual:@"kept"],@"恢复时删除新增键并保留后续字段");
    Check([account[@"p_current_liquidGlass_tab_enable"] isEqual:@"false"]&&![alchemy[@"values"] boolValue],@"恢复账号和 Alchemy 原值");
    Check(!Locked(globalPath),@"恢复后解除锁定");
    NSArray *before=@[[NSData dataWithContentsOfFile:globalPath]];
    setenv("WB_GLASS_FAIL_WRITE_SUFFIX","10001_WBAB2Configuration.plist",1);
    Check(![WeiboGlassSetEnabled(root,YES)[@"ok"] boolValue],@"第二文件失败返回错误");
    Check([[NSData dataWithContentsOfFile:globalPath] isEqual:before[0]],@"失败时回滚已写文件");
    unsetenv("WB_GLASS_FAIL_WRITE_SUFFIX");
    Check([WeiboGlassSetEnabled(root,YES)[@"ok"] boolValue]&&[WeiboGlassSetEnabled(root,NO)[@"ok"] boolValue],@"开关往返");
    Check([Read(root,@"WBAB2GlobalConfiguration.plist")[@"WBAB2ServerABDictionaryConfiguration"][@"p_current_liquidGlass_tab_enable"] isEqual:@"false"]&&!Locked(globalPath),@"关闭后写回 false 并解锁");
    Check(![WeiboGlassInspect([root stringByAppendingPathComponent:@"../Weibo"])[@"ok"] boolValue],@"拒绝跳转路径");
    NSString *external=[base stringByAppendingPathComponent:@"external.plist"];
    [NSFileManager.defaultManager moveItemAtPath:globalPath toPath:external error:NULL];
    [NSFileManager.defaultManager createSymbolicLinkAtPath:globalPath withDestinationPath:external error:NULL];
    NSData *externalBefore=[NSData dataWithContentsOfFile:external];
    Check(![WeiboGlassSetEnabled(root,YES)[@"ok"] boolValue]&&[[NSData dataWithContentsOfFile:external] isEqual:externalBefore],@"拒绝符号链接");
    [NSFileManager.defaultManager removeItemAtPath:base error:NULL];
    printf("Weibo file tests: %lu checks passed\n",(unsigned long)checks);
}return 0;}
