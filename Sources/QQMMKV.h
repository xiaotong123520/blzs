#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
@interface QQMMKV : NSObject
+ (nullable NSDictionary<NSString *, NSData *> *)entriesFromData:(NSData *)data metadata:(NSData *)metadata error:(NSError **)error;
+ (nullable NSDictionary<NSString *, NSData *> *)pairFromData:(NSData *)data metadata:(NSData *)metadata key:(NSString *)key value:(nullable NSData *)value error:(NSError **)error;
@end
NS_ASSUME_NONNULL_END
