#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
NSDictionary *JDGlassDiscover(void);
NSDictionary *JDGlassInspect(NSString *container);
NSDictionary *JDGlassSetEnabled(NSString *container, BOOL enabled);
NSDictionary *JDGlassRestoreOriginal(NSString *container);
NSString *JDGlassBackupRoot(void);
NS_ASSUME_NONNULL_END
