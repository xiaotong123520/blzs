//
//  XHSGlassStore.h
//  玻璃助手 —— 小红书（com.xingin.discover）液态玻璃数据层
//
//  移植自 VincentGan260/GlassForSlabs（GPL-3.0-or-later）
//  Sources/ObjC/ZBXHSStore.m，键名/路径/写入方式与上游一致；
//  容器定位与授权改走基底 GlassAssistant（GPL-3.0）的 SandboxAccess/WCSandbox。
//  本文件按 GPL-3.0-or-later 发布。
//

#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
NSDictionary *XHSGlassDiscover(void);
NSDictionary *XHSGlassInspect(NSString *container);
NSDictionary *XHSGlassSetEnabled(NSString *container, BOOL enabled);
NSDictionary *XHSGlassRestoreOriginal(NSString *container);
NSString *XHSGlassBackupRoot(void);
/// mode: 0 = 全局版（activation-profile），1 = 直板优化版（phone-profile），与 slabs ZBXHSStore applyMode 一致。
NSDictionary *XHSGlassSetEnabledMode(NSString *container, BOOL enabled, NSInteger mode);
NS_ASSUME_NONNULL_END
