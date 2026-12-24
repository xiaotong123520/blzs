//
//  YouTubeGlassStore.h
//  玻璃助手 —— YouTube（com.google.ios.youtube）液态玻璃数据层
//
//  移植自 VincentGan260/GlassForSlabs（GPL-3.0-or-later）
//  Sources/ObjC/ZBYouTubeStore.m，键名/路径/写入方式与上游一致；
//  容器定位与授权改走基底 GlassAssistant（GPL-3.0）的 SandboxAccess/WCSandbox。
//  本文件按 GPL-3.0-or-later 发布。
//

#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
NSDictionary *YouTubeGlassDiscover(void);
NSDictionary *YouTubeGlassInspect(NSString *container);
NSDictionary *YouTubeGlassSetEnabled(NSString *container, BOOL enabled);
NSDictionary *YouTubeGlassRestoreOriginal(NSString *container);
NSString *YouTubeGlassBackupRoot(void);
NS_ASSUME_NONNULL_END
