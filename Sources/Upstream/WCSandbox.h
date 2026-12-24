//
//  WCSandbox.h
//  沙盒扩展获取 + 微信数据容器定位。
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 跨应用访问方式。默认先试 worse_query，失败或不可用时回退到 hotd0g。
typedef NS_ENUM(NSInteger, WCSandboxRoute) {
    WCSandboxRouteAutomatic = 0,
    WCSandboxRoutePreferHotdog = 1,
    WCSandboxRouteWorseQueryOnly = 2,
};

/// 一次授权尝试的通道顺序。抽成纯函数，测试与设置页共用同一套规则。
typedef struct {
    BOOL hotdogEnabled;
    BOOL hotdogFirst;
    BOOL worseQueryEnabled;
    BOOL hotdogFallback;
} WCSandboxGrantPlan;

/// worse_query 不可用时忽略“仅 worse_query”，避免把唯一可用的 hotd0g 也关掉。
static inline WCSandboxRoute WCEffectiveSandboxRouteForAvailability(WCSandboxRoute requested, BOOL worseQueryAvailable) {
    if (requested == WCSandboxRouteWorseQueryOnly && !worseQueryAvailable) return WCSandboxRouteAutomatic;
    return requested;
}

/// isClone 的唯一定义：安装 Bundle ID 与签名 ID（application-identifier
/// 后缀，即 signingBundleID）两者都非空且不一致。多开改 ID、或签名工具
/// 改了 ID 都算；与原包 ID 无关——原包签名对不上为 YES，多开但签名已
/// 对齐为 NO。签名 ID 为空是读不到签名（另有 identity problem 说明），
/// 不冒充多开。所有判定处共用此函数，不要再各写一套。
static inline BOOL WCIsCloneBundleID(NSString *_Nullable bundleID, NSString *_Nullable signingBundleID) {
    return bundleID.length && signingBundleID.length &&
           ![bundleID isEqualToString:signingBundleID];
}

static inline WCSandboxGrantPlan WCSandboxPlanGrant(WCSandboxRoute requested, BOOL worseQueryAvailable) {
    WCSandboxRoute route = WCEffectiveSandboxRouteForAvailability(requested, worseQueryAvailable);
    WCSandboxGrantPlan plan;
    plan.worseQueryEnabled = worseQueryAvailable;
    plan.hotdogEnabled = !(route == WCSandboxRouteWorseQueryOnly && worseQueryAvailable);
    plan.hotdogFirst = plan.hotdogEnabled && (route == WCSandboxRoutePreferHotdog || !worseQueryAvailable);
    plan.hotdogFallback = plan.hotdogEnabled && !plan.hotdogFirst;
    return plan;
}

/// 访问层写入内存环形日志，改由设置页统一展示；不包含目标文件内容。
void WCSandboxLog(NSString *format, ...) NS_FORMAT_FUNCTION(1, 2);
NSString *WCSandboxLogText(void);

/// 本 App 签名里带的所有 App Group。
NSArray<NSString *> *WCEntitledAppGroups(void);

/// 选出一个可用的 App Group（优先本工程自己的）。
NSString *_Nullable WCResolvedAppGroup(void);

/// 为 path 申请沙盒扩展。成功返回 handle（>=0），失败返回 -1。
/// method 输出本次成功/失败的原因说明，用于诊断。
int64_t WCGrantAccess(NSString *path, NSString *_Nullable *_Nullable method);

/// 释放 WCGrantAccess 拿到的 handle。
void WCReleaseAccess(int64_t handle);

/// 当前系统版本是否仍支持 worse_query（iOS 26 起，且不是已修补的 27.3 beta 2+）。
BOOL WCWorseQueryOSSupported(void);
/// 当前安装能否实际尝试 worse_query：系统支持且取得了 App Group。
BOOL WCWorseQueryAvailable(void);

/// 读取 / 保存跨应用访问方式和缓存状态。
WCSandboxRoute WCSandboxAccessRoute(void);
void WCSetSandboxAccessRoute(WCSandboxRoute route);
NSDictionary<NSString *, id> *WCSandboxEnvironment(void);

/// 保存用户从“文件”选择的本地 FileProvider 书签，并运行一次真实连通测试。
BOOL WCSetHotdogCarrierURL(NSURL *url);
NSDictionary<NSString *, id> *WCTestHotdogAccess(void);

/// 定位微信的 Data 容器根目录，例如
/// /private/var/mobile/Containers/Data/Application/<UUID>
/// 失败返回 nil，diagnostic 输出尝试过程。
NSString *_Nullable WCWeChatDataContainer(NSString *_Nullable *_Nullable diagnostic);

/// 在微信 Data 容器里递归查找所有名为 mmexpt 的目录（可能多个账号）。
/// 对容器根申请扩展后遍历整棵子树，不依赖对目录层级的任何假设。
/// diagnostic 输出容器浅层结构、遍历统计和名字带 expt 的条目，便于定位。
NSArray<NSString *> *WCExptDirectories(NSString *_Nullable *_Nullable diagnostic);

/// 按目标 App 标识定位数据容器，复用上游发现流程。
NSString *_Nullable GlassDataContainerForBundleIdentifier(NSString *bundleIdentifier, NSString *_Nullable *_Nullable diagnostic);

NS_ASSUME_NONNULL_END
