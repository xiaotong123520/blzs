#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
NSDictionary *TaobaoGlassDiscover(void);
NSDictionary *TaobaoGlassInspect(NSString *container);
NSDictionary *TaobaoGlassSetEnabled(NSString *container, BOOL enabled);
NSDictionary *TaobaoGlassRestoreOriginal(NSString *container);
NSString *TaobaoGlassBackupRoot(void);
NS_ASSUME_NONNULL_END
