#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
extern NSString *const XGlassMainKey;
extern NSString *const XGlassSecondKey;
extern NSString *const XGlassNoHighlightsKey;
extern NSString *const XGlassHighlightsSettingKey;
extern NSString *const XGlassQuickComposerKey;
extern NSString *const XGlassPostZoomKey;
extern NSString *const XGlassScrollStepsKey;
extern NSString *const XGlassJetfuelKey;
@interface XFeatureArchive : NSObject
+ (nullable NSDictionary *)stateFromData:(NSData *)data error:(NSError **)error;
+ (nullable NSData *)patchData:(NSData *)data enabled:(BOOL)enabled error:(NSError **)error;
+ (nullable NSData *)restoreData:(NSData *)data original:(NSData *)original error:(NSError **)error;
+ (nullable NSData *)restoreData:(NSData *)data original:(NSData *)original highlightsOriginal:(NSData *)highlightsOriginal error:(NSError **)error;
+ (nullable NSData *)restoreData:(NSData *)data original:(NSData *)original highlightsOriginal:(NSData *)highlightsOriginal extensionsOriginal:(NSData *)extensionsOriginal error:(NSError **)error;
@end
NS_ASSUME_NONNULL_END
