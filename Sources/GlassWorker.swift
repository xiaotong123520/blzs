import Foundation

// 所有模块共用串行执行器，防止切换 App 时并发调用上游访问接口。
actor GlassWorker {
    static let shared = GlassWorker()

    func run<T: Sendable>(_ operation: @Sendable () -> T) -> T {
        operation()
    }
}
