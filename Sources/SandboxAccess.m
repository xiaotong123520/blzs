#import "SandboxAccess.h"
#import "Upstream/WCSandbox.h"

void GlassSandboxRecordDiagnostic(NSString *message) {
    WCSandboxLog(@"%@", message);
}

NSDictionary<NSString *, id> *GlassSandboxEnvironment(void) {
    return WCSandboxEnvironment();
}

BOOL GlassSandboxSetRoute(NSInteger route) {
    if (route < WCSandboxRouteAutomatic || route > WCSandboxRouteWorseQueryOnly) return NO;
    WCSetSandboxAccessRoute((WCSandboxRoute)route);
    return YES;
}

BOOL GlassSandboxSetHotdogCarrierURL(NSURL *url) {
    return WCSetHotdogCarrierURL(url);
}

NSDictionary<NSString *, id> *GlassSandboxTestHotdog(void) {
    return WCTestHotdogAccess();
}

NSString *GlassSandboxDiagnosticText(void) {
    return WCSandboxLogText() ?: @"";
}
