#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
NSDictionary *QQGlassEnvironment(void);
NSDictionary *QQGlassDiscover(void);
NSDictionary *QQGlassInspect(NSString *container);
NSDictionary *QQGlassSetEnabled(NSString *container, NSString *account, BOOL enabled);
NSDictionary *QQGlassRepairCache(NSString *container);
NSDictionary *QQGlassRestoreOriginal(NSString *container, NSString *account);
NSString *QQGlassBackupRoot(void);
NS_ASSUME_NONNULL_END
