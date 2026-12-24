#import <Foundation/Foundation.h>
#import "WCSandbox.h"

static int failures;

#define Check(condition) do { \
    if (!(condition)) { \
        fprintf(stderr, "FAIL %s:%d: %s\n", __func__, __LINE__, #condition); \
        failures++; \
    } \
} while (0)

static void CheckPlan(WCSandboxRoute requested, BOOL worseAvailable,
                      BOOL hotdogEnabled, BOOL hotdogFirst,
                      BOOL worseEnabled, BOOL hotdogFallback,
                      int line)
{
    WCSandboxGrantPlan plan = WCSandboxPlanGrant(requested, worseAvailable);
    if (plan.hotdogEnabled != hotdogEnabled || plan.hotdogFirst != hotdogFirst ||
        plan.worseQueryEnabled != worseEnabled || plan.hotdogFallback != hotdogFallback) {
        fprintf(stderr, "FAIL line %d: wrong grant plan for route %ld, worseAvailable=%d\n",
                line, (long)requested, worseAvailable);
        failures++;
    }
}

#define CHECK_PLAN(route, available, hotdogEnabled, hotdogFirst, worseEnabled, hotdogFallback) \
    CheckPlan((route), (available), (hotdogEnabled), (hotdogFirst), (worseEnabled), (hotdogFallback), __LINE__)

int main(void)
{
    @autoreleasepool {
        // 自动且 worse_query 可用：worse_query 优先，失败后回退 hotd0g。
        CHECK_PLAN(WCSandboxRouteAutomatic, YES, YES, NO, YES, YES);
        // worse_query 不可用（无 App Group / 已修补）：hotd0g 直接作为唯一通道。
        CHECK_PLAN(WCSandboxRouteAutomatic, NO, YES, YES, NO, NO);
        // 优先 hotd0g：先 hotd0g，失败后回退 worse_query。
        CHECK_PLAN(WCSandboxRoutePreferHotdog, YES, YES, YES, YES, NO);
        CHECK_PLAN(WCSandboxRoutePreferHotdog, NO, YES, YES, NO, NO);
        // 仅 worse_query：可用时完全禁用 hotd0g。
        CHECK_PLAN(WCSandboxRouteWorseQueryOnly, YES, NO, NO, YES, NO);
        // 仅 worse_query 但 worse_query 不可用时，不能把唯一的 hotd0g 也关掉。
        CHECK_PLAN(WCSandboxRouteWorseQueryOnly, NO, YES, YES, NO, NO);
        // isClone 唯一定义：Bundle ID 与签名 ID 都非空且不一致。
        Check(!WCIsCloneBundleID(@"app.lion7543.sunset456", @"app.lion7543.sunset456"));
        // 原包但签名对不上：旧硬编码定义判 NO，现判 YES。
        Check(WCIsCloneBundleID(@"app.lion7543.sunset456", @"com.signer.other"));
        // 多开但签名已对齐：旧硬编码定义判 YES，现判 NO。
        Check(!WCIsCloneBundleID(@"app.lion7543.sunset456.clone", @"app.lion7543.sunset456.clone"));
        Check(WCIsCloneBundleID(@"app.lion7543.sunset456.clone", @"app.lion7543.sunset456"));
        // 完全改名（非原 ID 前缀）同样只看两者是否一致。
        Check(!WCIsCloneBundleID(@"com.example.renamed", @"com.example.renamed"));
        Check(WCIsCloneBundleID(@"com.example.renamed", @"app.lion7543.sunset456"));
        // 通配签名后缀与 Bundle ID 不一致。
        Check(WCIsCloneBundleID(@"app.lion7543.sunset456", @"*"));
        // 读不到签名 ID / Bundle ID 时不冒充多开。
        Check(!WCIsCloneBundleID(@"app.lion7543.sunset456.clone", nil));
        Check(!WCIsCloneBundleID(@"app.lion7543.sunset456.clone", @""));
        Check(!WCIsCloneBundleID(nil, @"app.lion7543.sunset456"));
        Check(!WCIsCloneBundleID(@"", @"app.lion7543.sunset456"));
        Check(WCEffectiveSandboxRouteForAvailability(WCSandboxRouteWorseQueryOnly, NO) == WCSandboxRouteAutomatic);
        Check(WCEffectiveSandboxRouteForAvailability(WCSandboxRouteWorseQueryOnly, YES) == WCSandboxRouteWorseQueryOnly);
        Check(WCEffectiveSandboxRouteForAvailability(WCSandboxRoutePreferHotdog, NO) == WCSandboxRoutePreferHotdog);
        if (failures) {
            fprintf(stderr, "WCSandboxRoutingTests: %d failure(s)\n", failures);
            return 1;
        }
        puts("WCSandboxRoutingTests: all tests passed");
        return 0;
    }
}
