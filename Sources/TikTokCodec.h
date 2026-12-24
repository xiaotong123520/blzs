#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
@interface TikTokCodec : NSObject
+ (nullable NSDictionary *)blobState:(NSData *)data error:(NSError **)error;
+ (nullable NSData *)patchBlob:(NSData *)data enabled:(BOOL)enabled original:(nullable NSData *)original error:(NSError **)error;
+ (nullable NSDictionary *)chunkObject:(NSData *)data error:(NSError **)error;
+ (nullable NSData *)encodeChunk:(NSDictionary *)object error:(NSError **)error;
+ (nullable NSDictionary *)configurationState:(NSDictionary *)root error:(NSError **)error;
+ (nullable NSDictionary *)patchConfiguration:(NSDictionary *)root enabled:(BOOL)enabled original:(nullable NSDictionary *)original error:(NSError **)error;
@end
NS_ASSUME_NONNULL_END
