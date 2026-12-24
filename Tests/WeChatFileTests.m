#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import "WeChatGlassStore.h"
#import "ExptStore.h"
#import "ExptInsert.h"

static void Check(BOOL value, NSString *message) {
    if (!value) { fprintf(stderr, "FAIL: %s\n", message.UTF8String); exit(1); }
}
static void Varint(NSMutableData *data, uint64_t value) {
    do { uint8_t byte=value&0x7f; value>>=7; if(value)byte|=0x80; [data appendBytes:&byte length:1]; } while(value);
}
static NSData *Text(NSString *text) { return [text dataUsingEncoding:NSUTF8StringEncoding]; }
static void Bare(NSMutableData *data, NSData *value) { Varint(data,value.length);[data appendData:value]; }
static NSData *Container(NSDictionary<NSString *,NSData *> *pairs) {
    uint8_t header=0; NSData *result=[NSData dataWithBytes:&header length:1];
    for(NSString *key in [pairs.allKeys sortedArrayUsingSelector:@selector(compare:)])
        result=[WCExptInsert container:result byAppendingKey:key valueBytes:pairs[key]];
    return result;
}
static NSData *Item(uint32_t identifier, NSDictionary<NSString *,NSString *> *values) {
    NSMutableData *args=[NSMutableData data], *item=[NSMutableData data];
    for(NSString *key in [values.allKeys sortedArrayUsingSelector:@selector(compare:)]) { Bare(args,Text(key)); Bare(args,Text(values[key])); }
    Varint(item,8);Varint(item,identifier);Varint(item,50);Bare(item,args);return item;
}
static void Fixture(NSString *directory, NSDictionary *keys, NSDictionary *items) {
    [NSFileManager.defaultManager createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:NULL];
    [Container(keys) writeToFile:[directory stringByAppendingPathComponent:WCExptInsertKeyFile] atomically:YES];
    [Container(items) writeToFile:[directory stringByAppendingPathComponent:WCExptInsertItemFile] atomically:YES];
}
static NSData *Read(NSString *directory,NSString *file) { return [NSData dataWithContentsOfFile:[directory stringByAppendingPathComponent:file]]; }
static BOOL failNextKeyWrite=NO;
@interface WCExptStore (FaultInjection)
+ (BOOL)testWriteData:(NSData *)data toPath:(NSString *)path diagnostic:(NSString **)diag;
@end
@implementation WCExptStore (FaultInjection)
+ (BOOL)testWriteData:(NSData *)data toPath:(NSString *)path diagnostic:(NSString **)diag {
    if(failNextKeyWrite && [path.lastPathComponent isEqual:WCExptInsertKeyFile]) {
        failNextKeyWrite=NO;
        [Text(@"partial write") writeToFile:path atomically:NO];
        return NO;
    }
    return [self testWriteData:data toPath:path diagnostic:diag];
}
@end
int main(void) { @autoreleasepool {
    NSFileManager *fs=NSFileManager.defaultManager;
    NSString *root=[NSTemporaryDirectory() stringByAppendingPathComponent:[@"GlassWeChatFixture-" stringByAppendingString:NSUUID.UUID.UUIDString]];
    setenv("WECHAT_GLASS_FIXTURE",root.UTF8String,1);
    setenv("WECHAT_GLASS_BACKUP_ROOT",root.UTF8String,1);
    NSString *a=[root stringByAppendingPathComponent:@"Library/Caches/account-A/mmexpt"];
    NSString *b=[root stringByAppendingPathComponent:@"Library/Caches/account-B/mmexpt"];
    NSString *glass=WCExptKeyLiquidGlass,*duo=WCExptKeyDuoSearch;
    NSDictionary *baseKeys=@{@"unrelated":Text(@"2147483632")};
    NSDictionary *baseItems=@{@"2147483632":Item(2147483632,@{@"unrelated":@"keep"})};
    Fixture(a,baseKeys,baseItems); Fixture(b,baseKeys,baseItems);
    // 发现器返回 /private/var 路径时，Foundation 可能将其标准化为 /var。
    if ([root hasPrefix:@"/var/"]) {
        NSString *privateRoot=[@"/private" stringByAppendingString:root];
        NSString *privateAccount=[@"/private" stringByAppendingString:a];
        setenv("WECHAT_GLASS_FIXTURE",privateRoot.UTF8String,1);
        Check([WeChatGlassInspect(privateAccount)[@"ok"] boolValue],@"接受发现器返回的 /private/var 账号目录");
        setenv("WECHAT_GLASS_FIXTURE",root.UTF8String,1);
    }
    Check([WeChatGlassInspect(a)[@"ok"] boolValue],@"初始缓存可读取");
    Check([WeChatGlassInspect([a stringByAppendingString:@"/"])[@"ok"] boolValue],@"接受末尾带斜杠的账号目录");
    Check([WeChatGlassSetEnabled(a,glass,YES)[@"ok"] boolValue],@"开启微信液态玻璃");
    Check([WeChatGlassSetEnabled(a,duo,YES)[@"ok"] boolValue],@"开启微信搜索样式");
    WCExptKeyState *g=[WCExptInsert stateForKey:glass inDirectory:a],*d=[WCExptInsert stateForKey:duo inDirectory:a];
    Check([g.value isEqual:@"1"] && [d.value isEqual:@"1"] && ![g.exptId isEqual:d.exptId],@"两个开关独立编号，互不覆盖");
    Check([[WCExptInsert stateForKey:@"unrelated" inDirectory:a].value isEqual:@"keep"],@"保留原有实验值");
    Check(![WCExptInsert stateForKey:glass inDirectory:b].exists,@"账号隔离");
    Check([WeChatGlassSetEnabled(a,glass,NO)[@"ok"] boolValue],@"关闭时恢复原本不存在的主开关");
    Check(![WCExptInsert stateForKey:glass inDirectory:a].exists && [[WCExptInsert stateForKey:duo inDirectory:a].value isEqual:@"1"],@"恢复主开关保留搜索开关");
    Check([WeChatGlassRestoreOriginal(a,duo)[@"ok"] boolValue],@"恢复搜索原始设置");
    Check([Read(a,WCExptInsertKeyFile) isEqual:Container(baseKeys)] && [Read(a,WCExptInsertItemFile) isEqual:Container(baseItems)],@"新增开关往返后两个文件字节一致");

    NSData *shared=Item(123,@{glass:@"0",@"shared.alias":@"keep"});
    Fixture(b,@{glass:Text(@"123"),@"shared.alias":Text(@"123")},@{@"123":shared});
    Check([WeChatGlassSetEnabled(b,glass,YES)[@"ok"] boolValue],@"共享实验项可以独立开启");
    Check([[WCExptInsert stateForKey:@"shared.alias" inDirectory:b].itemBytes isEqual:shared],@"共享原条目字节保持不变");
    Check([WeChatGlassRestoreOriginal(b,glass)[@"ok"] boolValue],@"共享项可恢复原始映射");
    Check([[WCExptInsert stateForKey:glass inDirectory:b].itemBytes isEqual:shared],@"原始条目精确恢复");

    Method original=class_getClassMethod(WCExptStore.class,@selector(writeData:toPath:diagnostic:));
    Method replacement=class_getClassMethod(WCExptStore.class,@selector(testWriteData:toPath:diagnostic:));
    method_exchangeImplementations(original,replacement);
    NSData *beforeKey=Read(a,WCExptInsertKeyFile),*beforeItem=Read(a,WCExptInsertItemFile);
    failNextKeyWrite=YES;
    Check(![WeChatGlassSetEnabled(a,glass,YES)[@"ok"] boolValue],@"模拟第二文件部分写入失败");
    Check([Read(a,WCExptInsertKeyFile) isEqual:beforeKey] && [Read(a,WCExptInsertItemFile) isEqual:beforeItem],@"失败后两个文件都回滚");
    method_exchangeImplementations(original,replacement);
    [Text(@"bad container") writeToFile:[a stringByAppendingPathComponent:WCExptInsertKeyFile] atomically:YES];
    Check(![WeChatGlassSetEnabled(a,glass,YES)[@"ok"] boolValue],@"拒绝损坏缓存");
    Check(![WeChatGlassSetEnabled(a,@"unsupported.key",YES)[@"ok"] boolValue],@"拒绝未知开关");
    Check(![WeChatGlassInspect([a stringByAppendingString:@"/../mmexpt"])[@"ok"] boolValue],@"拒绝含路径跳转的账号目录");
    Check(![WeChatGlassInspect([root stringByAppendingString:@"/Library/./Caches/account-A/mmexpt"])[@"ok"] boolValue],@"拒绝含点组件的账号目录");
    Check(![WeChatGlassInspect([root stringByAppendingString:@"/Library//Caches/account-A/mmexpt"])[@"ok"] boolValue],@"拒绝含重复分隔符的账号目录");
    NSString *link=[root stringByAppendingPathComponent:@"alias"];
    [fs createSymbolicLinkAtPath:link withDestinationPath:b.stringByDeletingLastPathComponent error:NULL];
    Check(![WeChatGlassInspect([link stringByAppendingPathComponent:@"mmexpt"])[@"ok"] boolValue],@"拒绝符号链接目录");
    [fs removeItemAtPath:root error:NULL];
    puts("PASS: WeChat independent switches / account isolation / shared item preservation / exact restore / paired rollback / invalid cache and path rejection");
} return 0; }
