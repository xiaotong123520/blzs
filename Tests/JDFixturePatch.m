#import <Foundation/Foundation.h>
#import "JDGlassStore.h"
// 仅处理显式传入的离线副本，供实机验证生产编码器。
int main(int argc,const char *argv[]) { @autoreleasepool {
    if(argc!=3)return 2;
    NSString *root=[NSString stringWithUTF8String:argv[1]],*mode=[NSString stringWithUTF8String:argv[2]];
    setenv("JD_GLASS_FIXTURE",root.UTF8String,1);
    setenv("JD_GLASS_BACKUP_ROOT",[[root stringByAppendingString:@"-backups"] UTF8String],1);
    NSDictionary *result=[mode isEqual:@"restore"]?JDGlassRestoreOriginal(root):JDGlassSetEnabled(root,[mode isEqual:@"enable"]);
    NSData *data=[NSJSONSerialization dataWithJSONObject:result options:0 error:NULL];
    fwrite(data.bytes,1,data.length,stdout);fputc('\n',stdout);
    return [result[@"ok"] boolValue]?0:1;
}}
