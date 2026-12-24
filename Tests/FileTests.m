#import <Foundation/Foundation.h>
#import <zlib.h>
#import "QQMMKV.h"
#import "QQGlassStore.h"

static void Check(BOOL value,NSString *message) { if(!value){fprintf(stderr,"FAIL: %s\n",message.UTF8String);exit(1);} }
static void Put32(NSMutableData *data,NSUInteger offset,uint32_t value) {
    uint8_t *bytes=data.mutableBytes;for(unsigned i=0;i<4;i++)bytes[offset+i]=(value>>(i*8))&0xff;
}
static void Varint(NSMutableData *data,uint64_t value) {
    do{uint8_t b=value&0x7f;value>>=7;if(value)b|=0x80;[data appendBytes:&b length:1];}while(value);
}
static NSDictionary *Fixture(void) {
    NSMutableData *payload=[NSMutableData data];Varint(payload,0xffffff);
    for(NSString *key in @[@"unrelated.alpha",@"unrelated.beta"]) {
        NSData *name=[key dataUsingEncoding:NSUTF8StringEncoding];Varint(payload,name.length);[payload appendData:name];
        NSData *value=[@"preserved" dataUsingEncoding:NSUTF8StringEncoding];Varint(payload,value.length);[payload appendData:value];
    }
    NSMutableData *data=[NSMutableData dataWithLength:16384];Put32(data,0,(uint32_t)payload.length);
    [data replaceBytesInRange:NSMakeRange(4,payload.length) withBytes:payload.bytes];
    NSMutableData *meta=[NSMutableData dataWithLength:16384];Put32(meta,0,(uint32_t)crc32(0,payload.bytes,(uInt)payload.length));Put32(meta,4,4);Put32(meta,28,(uint32_t)payload.length);
    return @{@"data":data,@"crc":meta};
}
static NSDictionary *ReadPair(NSString *path) {
    return @{@"data":[NSData dataWithContentsOfFile:path],@"crc":[NSData dataWithContentsOfFile:[path stringByAppendingString:@".crc"]]};
}
int main(int argc,char **argv) {
 @autoreleasepool {
    Check(argc==2,@"需要资源目录");
    NSString *root=[NSTemporaryDirectory() stringByAppendingPathComponent:[@"QQGlassFixture-" stringByAppendingString:NSUUID.UUID.UUIDString]];
    NSString *backup=[root stringByAppendingPathComponent:@"ToolBackups"];
    setenv("QQ_GLASS_FIXTURE",root.UTF8String,1);setenv("QQ_GLASS_BACKUP_ROOT",backup.UTF8String,1);setenv("QQ_GLASS_RESOURCES",argv[1],1);
    NSFileManager *fs=NSFileManager.defaultManager;
    NSString *mmkvDir=[root stringByAppendingPathComponent:@"Documents/mmkv"],*preferencesDir=[root stringByAppendingPathComponent:@"Library/Preferences"];
    [fs createDirectoryAtPath:mmkvDir withIntermediateDirectories:YES attributes:nil error:NULL];
    [fs createDirectoryAtPath:preferencesDir withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *path=[mmkvDir stringByAppendingPathComponent:@"123456789_mmkv.UnitedConfig.storage"];
    NSString *prefsPath=[preferencesDir stringByAppendingPathComponent:@"com.tencent.mqq.plist"];
    NSDictionary *original=Fixture();
    [original[@"data"] writeToFile:path atomically:YES];[original[@"crc"] writeToFile:[path stringByAppendingString:@".crc"] atomically:YES];
    [@{@"lastRunningAppVersion":@"9.3.90.610",@"QUITheme_lastestThemeId":@1000,@"unrelated":@"keep"} writeToFile:prefsPath atomically:YES];
    NSError *error=nil;
    Check([QQMMKV entriesFromData:original[@"data"] metadata:original[@"crc"] error:&error].count==2,@"原始结构可解析");
    NSMutableData *broken=[original[@"crc"] mutableCopy];((uint8_t *)broken.mutableBytes)[0]^=1;
    Check([QQMMKV entriesFromData:original[@"data"] metadata:broken error:&error]==nil,@"拒绝 CRC 不匹配");
    NSString *cached=[root stringByAppendingPathComponent:@"Library/Caches/TabbarAnimation/1000/tab_recent_nor_new.json"];
    [fs createDirectoryAtPath:cached.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
    NSData *existing=[@"existing content must survive" dataUsingEncoding:NSUTF8StringEncoding];[existing writeToFile:cached atomically:YES];
    NSDictionary *repair=QQGlassRepairCache(root);
    Check([repair[@"ok"] boolValue] && [repair[@"filled"] unsignedIntegerValue]==31,@"只补齐 31 个缺失文件");
    Check([[NSData dataWithContentsOfFile:cached] isEqual:existing],@"已有动画字节保持不变");
    Check([QQGlassRepairCache(root)[@"filled"] unsignedIntegerValue]==0,@"缓存完整时零写入");
    NSDictionary *enable=QQGlassSetEnabled(root,@"123456789",YES);
    Check([enable[@"ok"] boolValue],enable[@"message"]);
    NSDictionary *pair=ReadPair(path),*entries=[QQMMKV entriesFromData:pair[@"data"] metadata:pair[@"crc"] error:NULL];
    uint8_t yes=1;
    Check([entries[@"qq_liquid_glass_enabled_key_switch"] isEqual:[NSData dataWithBytes:&yes length:1]],@"灰度值 true");
    Check([entries[@"quiswitch_use_liquid_glass_system_style_key_switch"] isEqual:[NSData dataWithBytes:&yes length:1]],@"样式灰度值 true");
    Check([entries[@"unrelated.alpha"] isEqual:[@"preserved" dataUsingEncoding:NSUTF8StringEncoding]],@"保留其他键");
    Check([[NSDictionary dictionaryWithContentsOfFile:prefsPath][@"qq_liquid_glass_enabled_123456789"] boolValue],@"账号用户开关 true");
    Check([QQGlassSetEnabled(root,@"123456789",NO)[@"ok"] boolValue],@"关闭可写入");
    Check([QQGlassRestoreOriginal(root,@"123456789")[@"ok"] boolValue],@"原始设置可恢复");
    pair=ReadPair(path);entries=[QQMMKV entriesFromData:pair[@"data"] metadata:pair[@"crc"] error:NULL];
    Check(entries[@"qq_liquid_glass_enabled_key_switch"]==nil,@"恢复不存在的原始灰度项");
    Check(entries[@"quiswitch_use_liquid_glass_system_style_key_switch"]==nil,@"恢复不存在的原始样式灰度项");
    Check([NSDictionary dictionaryWithContentsOfFile:prefsPath][@"qq_liquid_glass_enabled_123456789"]==nil,@"恢复不存在的用户开关");
    NSDictionary *beforeFailure=ReadPair(path);NSData *beforePreferences=[NSData dataWithContentsOfFile:prefsPath];
    setenv("QQ_GLASS_FAIL_WRITE_SUFFIX",".crc",1);
    NSDictionary *failed=QQGlassSetEnabled(root,@"123456789",YES);
    Check(![failed[@"ok"] boolValue],@"第二文件失败应返回失败");
    Check([ReadPair(path) isEqual:beforeFailure],@"第二文件失败后完整回滚 MMKV 文件对");
    Check([[NSData dataWithContentsOfFile:prefsPath] isEqual:beforePreferences],@"失败不改变 plist");
    Check(![QQGlassSetEnabled(root,@"../other",YES)[@"ok"] boolValue],@"拒绝路径型账号输入");
    [fs removeItemAtPath:root error:NULL];
    puts("PASS: MMKV CRC / per-account enable-disable-restore / preserve existing cache / idempotent repair / rollback / path validation");
 }
 return 0;
}
