#import <Foundation/Foundation.h>
#import "WCSandbox.h"
// 文件测试只使用临时目录，不执行上游的访问授权实现。
NSArray<NSString *> *WCEntitledAppGroups(void) { return @[@"fixture-group"]; }
NSString *WCResolvedAppGroup(void) { return @"fixture-group"; }
NSDictionary<NSString *, id> *WCSandboxEnvironment(void) { return @{@"groups":@[@"fixture-group"],@"ready":@YES}; }
int64_t WCGrantAccess(NSString *path,NSString **method) { return 0; }
void WCReleaseAccess(int64_t handle) {}
NSString *WCWeChatDataContainer(NSString **diagnostic) { return NSProcessInfo.processInfo.environment[@"QQ_GLASS_FIXTURE"]; }
NSArray<NSString *> *WCExptDirectories(NSString **diagnostic) { return @[]; }

NSString *GlassDataContainerForBundleIdentifier(NSString *bundleIdentifier, NSString **diagnostic) { return WCWeChatDataContainer(diagnostic); }
