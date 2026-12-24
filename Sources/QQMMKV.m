#import "GlassLocalization.h"
#import "QQMMKV.h"
#import <zlib.h>

static BOOL QQKVFail(NSError **error, NSString *message) {
    if (error) *error = [NSError errorWithDomain:@"QQGlass.MMKV" code:1 userInfo:@{NSLocalizedDescriptionKey:message}];
    return NO;
}
static uint32_t QQRead32(const uint8_t *bytes) {
    return (uint32_t)bytes[0] | ((uint32_t)bytes[1] << 8) | ((uint32_t)bytes[2] << 16) | ((uint32_t)bytes[3] << 24);
}
static void QQWrite32(uint8_t *bytes, uint32_t value) {
    for (unsigned index=0; index<4; index++) bytes[index] = (value >> (index*8)) & 0xff;
}
static BOOL QQVarint(const uint8_t *bytes, NSUInteger end, NSUInteger *position, uint64_t *value) {
    *value=0;
    for (unsigned shift=0; shift<70; shift+=7) {
        if (*position >= end) return NO;
        uint8_t byte=bytes[(*position)++];
        if (shift==63 && byte>1) return NO;
        *value |= ((uint64_t)(byte & 0x7f)) << shift;
        if (!(byte & 0x80)) return YES;
    }
    return NO;
}
static void QQAppendVarint(NSMutableData *output, uint64_t value) {
    do {
        uint8_t byte=value & 0x7f;
        value >>= 7;
        if (value) byte |= 0x80;
        [output appendBytes:&byte length:1];
    } while(value);
}

@implementation QQMMKV
+ (NSDictionary<NSString *,NSData *> *)entriesFromData:(NSData *)data metadata:(NSData *)metadata error:(NSError **)error {
    if (data.length<8 || data.length>64*1024*1024 || metadata.length<112 || metadata.length>65536) {
        QQKVFail(error,GLText(@"配置文件大小或元数据结构不支持")); return nil;
    }
    const uint8_t *bytes=data.bytes, *meta=metadata.bytes;
    uint32_t version=QQRead32(meta+4), actual=QQRead32(meta+28);
    if ((version!=3 && version!=4) || actual<1 || actual>data.length-4) {
        QQKVFail(error,GLText(@"配置文件版本或有效长度不支持")); return nil;
    }
    // 仅处理已验证的无加密、无键过期格式。
    for (NSUInteger index=12; index<28; index++) if (meta[index]) {
        QQKVFail(error,GLText(@"当前配置使用加密格式，未进行修改")); return nil;
    }
    if (version>=4 && (meta[104] & 1)) {
        QQKVFail(error,GLText(@"当前配置启用了键过期格式，未进行修改")); return nil;
    }
    if ((uint32_t)crc32(0,bytes+4,actual)!=QQRead32(meta)) {
        QQKVFail(error,GLText(@"配置与 CRC 文件不匹配，请完全退出 QQ 后重试")); return nil;
    }
    NSUInteger position=4, end=4+actual;
    uint64_t ignored=0;
    if (!QQVarint(bytes,end,&position,&ignored)) {
        QQKVFail(error,GLText(@"无法解析配置容器头")); return nil;
    }
    NSMutableDictionary *entries=[NSMutableDictionary dictionary];
    while(position<end) {
        uint64_t keySize=0, valueSize=0;
        if (!QQVarint(bytes,end,&position,&keySize) || keySize>end-position) {
            QQKVFail(error,GLText(@"配置键长度越界")); return nil;
        }
        if (!keySize) continue;
        NSString *key=[[NSString alloc] initWithBytes:bytes+position length:(NSUInteger)keySize encoding:NSUTF8StringEncoding];
        position+=(NSUInteger)keySize;
        if (!key || !QQVarint(bytes,end,&position,&valueSize) || valueSize>end-position) {
            QQKVFail(error,GLText(@"配置值结构无法完整解析")); return nil;
        }
        if (valueSize) entries[key]=[NSData dataWithBytes:bytes+position length:(NSUInteger)valueSize];
        else [entries removeObjectForKey:key];
        position+=(NSUInteger)valueSize;
    }
    return entries;
}
+ (NSDictionary<NSString *,NSData *> *)pairFromData:(NSData *)data metadata:(NSData *)metadata key:(NSString *)key value:(NSData *)value error:(NSError **)error {
    NSDictionary *original=[self entriesFromData:data metadata:metadata error:error];
    if (!original) return nil;
    if (!key.length || key.length>4096 || value.length>1024*1024) {
        QQKVFail(error,GLText(@"目标配置项不合法")); return nil;
    }
    NSData *old=original[key];
    if ((!old && !value) || [old isEqual:value]) return @{@"data":data,@"crc":metadata};
    NSMutableData *record=[NSMutableData data];
    NSData *keyBytes=[key dataUsingEncoding:NSUTF8StringEncoding];
    QQAppendVarint(record,keyBytes.length);
    [record appendData:keyBytes];
    QQAppendVarint(record,value.length);
    if (value) [record appendData:value];
    uint32_t previous=QQRead32((const uint8_t *)metadata.bytes+28);
    if (record.length>UINT32_MAX-previous || previous+record.length>64*1024*1024-4) {
        QQKVFail(error,GLText(@"配置文件增长超过限制")); return nil;
    }
    uint32_t actual=previous+(uint32_t)record.length;
    NSMutableData *updated=[data mutableCopy];
    if (actual+4>updated.length) updated.length=((actual+4+16383)/16384)*16384;
    [updated replaceBytesInRange:NSMakeRange(4+previous,record.length) withBytes:record.bytes];
    // 同步旧头长度，兼容 QQ 的已有读取路径。
    QQWrite32(updated.mutableBytes,actual);
    NSMutableData *newMeta=[metadata mutableCopy];
    QQWrite32(newMeta.mutableBytes,(uint32_t)crc32(0,(const Bytef *)updated.bytes+4,actual));
    QQWrite32((uint8_t *)newMeta.mutableBytes+28,actual);
    NSDictionary *parsed=[self entriesFromData:updated metadata:newMeta error:error];
    if (!parsed) return nil;
    NSMutableDictionary *remaining=[parsed mutableCopy], *expected=[original mutableCopy];
    [remaining removeObjectForKey:key]; [expected removeObjectForKey:key];
    if (![remaining isEqual:expected] || (value && ![parsed[key] isEqual:value]) || (!value && parsed[key])) {
        QQKVFail(error,GLText(@"写入前回读比较失败，未修改文件")); return nil;
    }
    return @{@"data":updated,@"crc":newMeta};
}
@end
