//
//  GlassPortCommon.h
//  玻璃助手 —— 移植模块公共层（小红书 / 企业微信 / 大众点评 / YouTube 共用）
//
//  移植来源：VincentGan260/GlassForSlabs（GPL-3.0-or-later）
//  Sources/ObjC/ZBStoreCommon.m、ZBBackend.m 的文件读写/冻结/备份工具，
//  以及 ZBStores.h 的 ZBResult 返回约定；容器定位与沙盒授权改走基底
//  GlassAssistant（ssdsl0126，GPL-3.0）的 GlassDataContainerForBundleIdentifier
//  与 WCGrantAccess（worse_query 优先、hotd0g 兜底，见 Upstream/WCSandbox.h）。
//  本文件按 GPL-3.0-or-later 发布。
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// slabs ZBResult 的基底等价物：{ok, message, log, ...info}。
NSDictionary *GPResult(BOOL ok, NSString *message, NSString *_Nullable log,
                       NSDictionary *_Nullable info);
NSDictionary *GPFailure(NSString *message);

/// 备份目录 Documents/Backups/<name>（slabs ZBBackupDir 同款布局）。
NSString *GPBackupDir(NSString *name);

/// 文件工具（移植自 slabs ZBBackend.m / ZBStoreCommon.m，语义一致）。
NSData *_Nullable GPReadData(NSString *path, NSError *_Nullable *_Nullable err);
BOOL GPWriteData(NSString *path, NSData *data, NSError *_Nullable *_Nullable err);
BOOL GPWritePreserve(NSString *path, NSData *data, NSError *_Nullable *_Nullable err);
BOOL GPFileExists(NSString *path);
BOOL GPIsDirectory(NSString *path);
BOOL GPIsFrozen(NSString *path);
BOOL GPSetFrozen(NSString *path, BOOL frozen);
NSString *GPTimestamp(void);
NSString *GPErrText(NSError *_Nullable err);
NSString *GPMD5Hex(NSData *data);
NSString *GPSHA256Hex(NSData *data);
void GPLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);

/// 容器身份串（去掉 /private 前缀，与 Taobao 模块 TBIdentity 一致）。
NSString *GPIdentity(NSString *root);

/// 按 Bundle ID 定位数据容器：{ok, container, diagnostic}（Taobao/JD Discover 同款）。
NSDictionary *GPDiscover(NSString *bundleIdentifier);

/// 校验容器路径并申请沙盒扩展后执行 operation（Taobao TBWithRoot 同款）。
NSDictionary *GPWithContainer(NSString *container, NSString *appName,
                              NSDictionary *(^operation)(NSString *root));

NS_ASSUME_NONNULL_END
