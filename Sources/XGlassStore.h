#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
NSDictionary *XGlassDiscover(void);
NSDictionary *XGlassInspect(NSString *container);
NSDictionary *XGlassSetEnabled(NSString *container, NSString *account, BOOL enabled);
NSDictionary *XGlassRestoreOriginal(NSString *container, NSString *account);
NSString *XGlassBackupRoot(void);
NS_ASSUME_NONNULL_END
