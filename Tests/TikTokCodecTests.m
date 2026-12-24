#import <Foundation/Foundation.h>
#import "TikTokCodec.h"
#import "Vendor/Zstd/zstd.h"
#if TIKTOK_CODEC_TESTING
extern void TikTokCodecSetUIDAvailableForTesting(BOOL available);
#endif
static NSUInteger checks;
static void Check(BOOL value) { if(!value){fprintf(stderr,"TikTokCodec check %lu failed\n",(unsigned long)checks+1);exit(1);}checks++; }
static NSData *Blob(NSDictionary *root) {
    NSData *raw=[NSKeyedArchiver archivedDataWithRootObject:root requiringSecureCoding:NO error:nil];
    NSMutableData *out=[NSMutableData dataWithBytes:"ttzip\1" length:6],*compressed=[NSMutableData dataWithLength:ZSTD_compressBound(raw.length)];
    size_t n=ZSTD_compress(compressed.mutableBytes,compressed.length,raw.bytes,raw.length,3);Check(!ZSTD_isError(n));compressed.length=n;[out appendData:compressed];return out;
}
static NSData *PlainBlob(NSDictionary *root) {
    return [NSKeyedArchiver archivedDataWithRootObject:root requiringSecureCoding:NO error:nil];
}
static NSData *StreamBlob(NSDictionary *root) {
    NSData *raw=PlainBlob(root);
    ZSTD_CCtx *context=ZSTD_createCCtx();Check(context!=NULL);
    Check(!ZSTD_isError(ZSTD_CCtx_setParameter(context,ZSTD_c_contentSizeFlag,0)));
    NSMutableData *compressed=[NSMutableData dataWithLength:ZSTD_compressBound(raw.length)];
    size_t n=ZSTD_compress2(context,compressed.mutableBytes,compressed.length,raw.bytes,raw.length);ZSTD_freeCCtx(context);
    Check(!ZSTD_isError(n));compressed.length=n;
    NSMutableData *out=[NSMutableData dataWithBytes:"ttzip\1" length:6];[out appendData:compressed];return out;
}
static NSDictionary *Decode(NSData *data) {
    NSData *raw=data;
    if(memcmp(data.bytes,"bplist00",8)) {
        const void *bytes=(const uint8_t *)data.bytes+6;size_t count=data.length-6;
        unsigned long long n=ZSTD_getFrameContentSize(bytes,count);
        if(n==ZSTD_CONTENTSIZE_UNKNOWN)n=4*1024*1024;
        Check(n<128*1024*1024);
        NSMutableData *decoded=[NSMutableData dataWithLength:(NSUInteger)n];
        size_t length=ZSTD_decompress(decoded.mutableBytes,decoded.length,bytes,count);Check(!ZSTD_isError(length));decoded.length=length;raw=decoded;
    }
    NSSet *classes=[NSSet setWithArray:@[NSDictionary.class,NSArray.class,NSString.class,NSNumber.class,NSData.class,NSDate.class,NSSet.class,NSNull.class]];
    NSError *error=nil;NSDictionary *root=[NSKeyedUnarchiver unarchivedObjectOfClasses:classes fromData:raw error:&error];Check(root && !error);return root;
}
int main(int argc,const char *argv[]) { @autoreleasepool {
    NSString *group=@"ttk_tabbar_liquid_glass_config",*main=@"ttk_tabbar_liquid_glass_enabled",*non=@"ttk_tabbar_non_fullscreen_liquid_glass_enabled";
    NSDictionary *original=@{group:@{main:@NO,@"other":@"preserve"},@"sharedFalse":@NO,@"array":@[@1,@"unchanged"],@"large":@9007199254740993LL};
    NSData *blob=Blob(original);NSError *error=nil;
#if TIKTOK_CODEC_TESTING
    // 格式正确但运行时接口不可用时，不能误报文件格式不匹配。
    TikTokCodecSetUIDAvailableForTesting(NO);
    Check(![TikTokCodec blobState:blob error:&error] && error.code==100);
    Check([error.localizedDescription containsString:@"头部正确"]);
    TikTokCodecSetUIDAvailableForTesting(YES);error=nil;
#endif
    NSData *unknown=[@"unknown!unsupported" dataUsingEncoding:NSUTF8StringEncoding];
    Check(![TikTokCodec blobState:unknown error:&error] && error.code==102);
    Check([error.userInfo[@"TikTokBlobLength"] unsignedIntegerValue]==unknown.length);
    Check([error.userInfo[@"TikTokBlobHeader"] isEqual:@"756e6b6e6f776e21"]);
    error=nil;
    Check(![TikTokCodec blobState:NSData.data error:&error] && error.code==101);
    error=nil;
    NSDictionary *state=[TikTokCodec blobState:blob error:&error];Check(state && !error && ![state[@"main"] boolValue]);
    NSData *on=[TikTokCodec patchBlob:blob enabled:YES original:nil error:&error];Check(on && !error);
    NSDictionary *decoded=Decode(on);Check([decoded[@"sharedFalse"] isEqual:@NO]);Check([decoded[@"array"] isEqual:original[@"array"]]);Check([decoded[@"large"] isEqual:original[@"large"]]);
    Check([decoded[group][main] isEqual:@YES] && [decoded[group][non] isEqual:@YES] && [decoded[group][@"other"] isEqual:@"preserve"]);
    Check([[TikTokCodec patchBlob:on enabled:YES original:nil error:&error] isEqual:on]);
    NSData *restored=[TikTokCodec patchBlob:on enabled:NO original:blob error:&error];Check([Decode(restored) isEqual:original]);
    NSMutableDictionary *updated=[decoded mutableCopy],*newGroup=[decoded[group] mutableCopy];newGroup[@"later"]=@42;updated[group]=newGroup;updated[@"new"]=@"server";
    NSDictionary *merged=Decode([TikTokCodec patchBlob:Blob(updated) enabled:NO original:blob error:&error]);
    Check([merged[@"new"] isEqual:@"server"] && [merged[group][@"later"] isEqual:@42] && !merged[group][non] && [merged[group][main] isEqual:@NO]);
    NSData *missing=Blob(@{@"unrelated":@NO});NSData *added=[TikTokCodec patchBlob:missing enabled:YES original:nil error:&error];Check([Decode(added)[group][non] isEqual:@YES]);
    Check([Decode([TikTokCodec patchBlob:added enabled:NO original:missing error:&error]) isEqual:@{@"unrelated":@NO}]);
    NSData *off=[TikTokCodec patchBlob:on enabled:NO original:nil error:&error];Check(![[TikTokCodec blobState:off error:&error][@"main"] boolValue] && ![[TikTokCodec blobState:off error:&error][@"nonFullscreen"] boolValue]);
    // 格式矩阵：压缩与未压缩均完整验证，备份格式改变也只还原目标字段。
    for(NSNumber *compressed in @[@NO,@YES]) {
        NSData *input=compressed.boolValue?Blob(original):PlainBlob(original);
        NSData *enabled=[TikTokCodec patchBlob:input enabled:YES original:nil error:&error];Check(enabled && !error);
        Check(memcmp(enabled.bytes,input.bytes,compressed.boolValue?6:8)==0);
        Check([[TikTokCodec blobState:enabled error:&error][@"encoding"] isEqual:compressed.boolValue?@"ttzip-zstd":@"bplist"]);
        Check([Decode(enabled)[@"sharedFalse"] isEqual:@NO]);
        Check([[TikTokCodec patchBlob:enabled enabled:YES original:nil error:&error] isEqual:enabled]);
        for(NSNumber *savedCompressed in @[@NO,@YES]) {
            NSData *saved=savedCompressed.boolValue?Blob(original):PlainBlob(original);
            NSData *restored=[TikTokCodec patchBlob:enabled enabled:NO original:saved error:&error];Check(restored && !error);
            Check(memcmp(restored.bytes,input.bytes,compressed.boolValue?6:8)==0);
            Check([Decode(restored) isEqual:original]);
        }
        NSDictionary *noGroup=@{@"unrelated":@NO};
        NSData *absent=compressed.boolValue?Blob(noGroup):PlainBlob(noGroup);
        NSData *addedGroup=[TikTokCodec patchBlob:absent enabled:YES original:nil error:&error];Check(addedGroup!=nil);
        Check([Decode([TikTokCodec patchBlob:addedGroup enabled:NO original:absent error:&error]) isEqual:noGroup]);
        NSDictionary *shared=@{group:original[group],@"groupAlias":original[group],@"falseAlias":@NO};
        NSData *aliased=compressed.boolValue?Blob(shared):PlainBlob(shared);
        NSDictionary *changed=Decode([TikTokCodec patchBlob:aliased enabled:YES original:nil error:&error]);
        Check([changed[@"groupAlias"] isEqual:original[group]] && [changed[@"falseAlias"] isEqual:@NO]);
    }
    NSData *stream=StreamBlob(original);
    Check(ZSTD_getFrameContentSize((const uint8_t *)stream.bytes+6,stream.length-6)==ZSTD_CONTENTSIZE_UNKNOWN);
    NSData *streamOn=[TikTokCodec patchBlob:stream enabled:YES original:nil error:&error];Check(streamOn && !error);
    Check([Decode(streamOn)[group][main] isEqual:@YES]);
    error=nil;Check(![TikTokCodec blobState:[stream subdataWithRange:NSMakeRange(0,stream.length-1)] error:&error] && error);error=nil;
    for(NSData *bad in @[[NSData data],[@"ttzip\2bad" dataUsingEncoding:NSUTF8StringEncoding],Blob(@{group:@{main:@1}}),Blob(@{group:@"bad"})]) { error=nil;Check(![TikTokCodec blobState:bad error:&error] && error); }
    NSData *chunk=[TikTokCodec encodeChunk:original error:nil];Check([[TikTokCodec chunkObject:chunk error:nil] isEqual:original]);
    NSMutableData *bad=[chunk mutableCopy];((uint8_t *)bad.mutableBytes)[8]^=1;error=nil;Check(![TikTokCodec chunkObject:bad error:&error] && error);
    if(argc>1){
        NSString *path=[NSString stringWithUTF8String:argv[1]];
        Check([blob writeToFile:path atomically:YES]);
        Check([PlainBlob(original) writeToFile:[path stringByAppendingString:@".bplist"] atomically:YES]);
    }
    if(argc>2) {
        NSData *real=[NSData dataWithContentsOfFile:[NSString stringWithUTF8String:argv[2]]];Check(real!=nil);
        error=nil;NSDictionary *before=[TikTokCodec blobState:real error:&error];Check(before && !error);
        NSData *patched=[TikTokCodec patchBlob:real enabled:YES original:nil error:&error];Check(patched && !error);
        NSDictionary *after=[TikTokCodec blobState:patched error:&error];Check([after[@"main"] boolValue] && [after[@"nonFullscreen"] boolValue]);
        Check([before[@"encoding"] isEqual:after[@"encoding"]]);
        NSDictionary *a=Decode(real),*b=Decode(patched);NSMutableDictionary *expected=[a mutableCopy],*g=[a[group] mutableCopy]?:[NSMutableDictionary dictionary];g[main]=@YES;g[non]=@YES;expected[group]=g;Check([b isEqual:expected]);
        Check([Decode([TikTokCodec patchBlob:patched enabled:NO original:real error:&error]) isEqual:a]);
        printf("TikTok real fixture: other fields and shared references preserved\n");
    }
    printf("TikTokCodecTests: %lu checks passed\n",(unsigned long)checks);
}return 0; }
