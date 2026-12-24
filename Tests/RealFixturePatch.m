#import <Foundation/Foundation.h>
#import "QQMMKV.h"
// 可选的实际配置兼容检查：输入输出均为离线副本。
int main(int argc,char **argv) {
 @autoreleasepool {
    if(argc!=4)return 2;
    NSString *input=@(argv[1]),*output=@(argv[2]);
    uint8_t value=atoi(argv[3])?1:0;
    NSError *error=nil;
    NSDictionary *pair=[QQMMKV pairFromData:[NSData dataWithContentsOfFile:input]
                                 metadata:[NSData dataWithContentsOfFile:[input stringByAppendingString:@".crc"]]
                                      key:@"qq_liquid_glass_enabled_key_switch"
                                    value:[NSData dataWithBytes:&value length:1] error:&error];
    if(!pair){fprintf(stderr,"%s\n",error.localizedDescription.UTF8String);return 3;}
    if(![pair[@"data"] writeToFile:output atomically:YES]||![pair[@"crc"] writeToFile:[output stringByAppendingString:@".crc"] atomically:YES])return 4;
    puts("离线副本写入完成");
 }
 return 0;
}
