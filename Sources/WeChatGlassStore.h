#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
NSDictionary *WeChatGlassDiscover(void);
NSDictionary *WeChatGlassInspect(NSString *directory);
NSDictionary *WeChatGlassSetEnabled(NSString *directory, NSString *key, BOOL enabled);
NSDictionary *WeChatGlassRestoreOriginal(NSString *directory, NSString *key);
NSString *WeChatGlassBackupRoot(void);
NS_ASSUME_NONNULL_END
