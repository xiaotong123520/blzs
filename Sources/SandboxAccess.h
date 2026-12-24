#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// 供 SwiftUI 设置页使用的访问状态（只读取本地状态，不连接 XPC）。
NSDictionary<NSString *, id> *GlassSandboxEnvironment(void);

/// route: 0 自动，1 优先 hotd0g，2 仅 worse_query。
BOOL GlassSandboxSetRoute(NSInteger route);

/// 保存 UIDocumentPicker 返回的本地文件夹书签。
BOOL GlassSandboxSetHotdogCarrierURL(NSURL *url);

/// 通过 hotd0g 列出 Application 容器父目录；会在后台线程等待 XPC 返回。
NSDictionary<NSString *, id> *GlassSandboxTestHotdog(void);

/// 访问层内存日志，供设置页复制给维护者排查。
NSString *GlassSandboxDiagnosticText(void);

/// 模块向统一访问日志补充只读定位结果。
void GlassSandboxRecordDiagnostic(NSString *message);

NS_ASSUME_NONNULL_END
