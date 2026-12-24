import Combine
import SwiftUI
import UIKit

// 真实 App 图标：按 Bundle ID 查 iTunes Lookup 的 artworkUrl 在线加载，
// 内存 + 磁盘双缓存；查不到/断网时回退到调用方给的占位（SF Symbol）。
// 图标来自 Apple 公开接口，仅作界面标识展示。
@MainActor
final class AppIconLoader: ObservableObject {
    @Published private(set) var image: UIImage?
    private let bundleID: String?
    /// 是否有在途加载（与“已完成”分开：失败后下次 onAppear 可重试，
    /// 不再像旧 started 一样一次失败永久占位）。
    private var loading = false
    /// 已成功完成时所用的直链 URL（外层 nil = 未成功过；.some(nil) = 无直链走 lookup/缓存成功）。
    /// 热更新后 iconURL 出现/变化时与之不一致，下次 onAppear 重新拉取，不被旧成功挡住。
    private var completedDirectURL: String?? = nil
    /// 上次失败（直链 + 时刻）：同直链 15 秒内 onAppear 不重复重试，防离线时
    /// 列表滚动反复触发每图标 5 区 lookup；直链变更或清缓存则立即放行。
    private var lastFailure: (directURL: String?, at: Date)? = nil
    /// 清缓存代次：清理后在途加载结果作废，已显示图标立即撤下。
    private var loadGeneration = 0

    init(bundleID: String?) { self.bundleID = bundleID }

    /// 清理缓存时调用：撤下已显示图标并复位，下次 onAppear 重新加载。
    func resetAfterCacheClear() {
        loadGeneration += 1
        image = nil
        loading = false
        completedDirectURL = nil
        lastFailure = nil
    }

    func load() {
        guard !loading, let bundleID, !bundleID.isEmpty else { return }
        // 热更新 config 的 iconURLs 优先（详情页图标可远程修复），失败在缓存层内再走 iTunes Lookup。
        let directURL = HotUpdateStore.shared.iconURL(for: bundleID)
        if let completed = completedDirectURL, completed == directURL, image != nil { return }
        if let failure = lastFailure, failure.directURL == directURL,
           Date().timeIntervalSince(failure.at) < 15 { return }
        if let cached = AppIconCache.shared.image(for: bundleID) {
            image = cached
            if directURL == nil { completedDirectURL = .some(nil); lastFailure = nil; return }
            // 有直链时缓存只作占位展示，仍拉直链刷新（与旧行为一致）。
        }
        loading = true
        let gen = loadGeneration
        // 记下缓存代次：清缓存后才轮到执行的在途任务不得重新下载回填（见 fetch 的 expectedGeneration）。
        let cacheGen = AppIconCache.shared.currentGeneration()
        // weak self：视图消失后 loader 可释放，不被串行重试请求拖住；
        // 缓存层在途任务由 inflight 持有，仍会完成并回填缓存。
        Task { [weak self] in
            let img = await AppIconCache.shared.fetch(bundleID: bundleID, directURL: directURL,
                                                      expectedGeneration: cacheGen)
            // 已清缓存并可能已开始新一轮加载：旧任务不得改 loading/completed 状态，
            // 否则会误放行重复加载或把新尝试标记完成。resetAfterCacheClear 已复位旧状态。
            guard let self, gen == loadGeneration else { return }
            loading = false
            if let img {
                image = img
                completedDirectURL = .some(directURL)
                lastFailure = nil
            } else {
                lastFailure = (directURL, Date())
            }
            // 失败：completedDirectURL 不更新（仍未完成或与当前直链不一致），
            // 已显示的旧缓存保留，下次 onAppear 重试；不在本次出现内自动连环重试。
        }
    }
}

final class AppIconCache: @unchecked Sendable {
    static let shared = AppIconCache()
    /// 清理完成通知：已显示的 RemoteAppIcon 据此撤下图标（loader 复位）。
    static let didClearNotification = Notification.Name("GlassAssistant.AppIconCacheDidClear")
    private let memory = NSCache<NSString, UIImage>()
    private let lock = NSLock()
    /// 在途下载登记：每 cacheKey 至多一个任务，直链与 lookup 在同一任务内串行 fallback，
    /// 不再各下各的竞写同一缓存键。id 供完成时按身份清理（见 fetch）。
    private struct InflightEntry {
        let id: UUID
        let generation: Int
        let directURL: String?
        let task: Task<UIImage?, Never>
    }
    private var inflight: [String: InflightEntry] = [:]
    /// 清缓存代次（lock 保护）：清理前启动的下载/回填一律作废，不得复活缓存。
    private var generation = 0
    func currentGeneration() -> Int {
        lock.lock(); defer { lock.unlock() }
        return generation
    }
    /// 代次未变才写内存+磁盘（校验与写入同锁，与 clear 的代次递增互斥）。
    private func store(_ img: UIImage, data: Data, key: String, generation gen: Int) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard gen == generation else { return false }
        memory.setObject(img, forKey: key as NSString)
        if let dir = diskDir, let file = diskURL(key) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
        return true
    }

    private var diskDir: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("AppIcons", isDirectory: true)
    }
    private func diskURL(_ bundleID: String) -> URL? {
        diskDir?.appendingPathComponent(bundleID.replacingOccurrences(of: "/", with: "_") + ".png")
    }

    func image(for bundleID: String) -> UIImage? {
        // 内存命中与 clear 的 removeAll 同锁：要么清前命中，要么清后未命中，
        // 不会在清缓存中途把已清图标交回。
        lock.lock()
        let gen = generation
        if let img = memory.object(forKey: bundleID as NSString) { lock.unlock(); return img }
        lock.unlock()
        if let url = diskURL(bundleID), let data = try? Data(contentsOf: url),
           let img = UIImage(data: data) {
            // 读盘期间被清缓存：不回填内存，也不把已清图标交回显示。
            lock.lock(); defer { lock.unlock() }
            guard gen == generation else { return nil }
            memory.setObject(img, forKey: bundleID as NSString)
            return img
        }
        return nil
    }

    var cacheBytes: Int64 {
        guard let dir = diskDir,
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])
        else { return 0 }
        return files.reduce(0) { $0 + Int64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }
    /// 清图标内存缓存（NSCache）+ 磁盘缓存 + 在途下载，并通知已显示图标撤下。
    /// 只删 Caches/AppIcons，不动 Documents/Backups 备份与设置。
    /// @MainActor：调用方是设置页（主线程），通知同步送达各 loader 并在任何
    /// 新一轮主线程 load() 之前完成复位，避免异步通知晚到误杀清后新加载、
    /// 图标停在占位且无下一次 onAppear。内存/磁盘删除与代次递增同锁：
    /// 清后新建下载的回填不会被延迟执行的删除误删。
    @MainActor func clear() {
        lock.lock()
        generation += 1
        let tasks = inflight.values.map(\.task)
        inflight.removeAll()
        memory.removeAllObjects()
        if let dir = diskDir { try? FileManager.default.removeItem(at: dir) }
        lock.unlock()
        // 直链与 lookup 同在 inflight 内，一并取消；取消后下载任务在各阶段
        // 检查 isCancelled/代次，不再 fallback 重新下载、也不回填 URLCache/磁盘。
        tasks.forEach { $0.cancel() }
        NotificationCenter.default.post(name: Self.didClearNotification, object: nil)
    }
    func preload(bundleIDs: [String]) {
        // 先记代次再排队：清缓存后才轮到执行的预载任务直接作废，不复活缓存。
        let gen = currentGeneration()
        for id in bundleIDs where image(for: id) == nil {
            let directURL = HotUpdateStore.shared.iconURL(for: id)
            Task { _ = await fetch(bundleID: id, directURL: directURL, expectedGeneration: gen) }
        }
    }

    /// 取图标：同 bundleID 并发调用去重为一个在途任务（直链优先、失败 lookup fallback，
    /// 均在任务内串行）。expectedGeneration 非 nil 时，代次已变（清过缓存）直接返回 nil，
    /// 不加入清后新建任务、不重新下载。等待者被取消不取消共享任务（清缓存是唯一取消方）。
    func fetch(bundleID: String, directURL: String? = nil, expectedGeneration: Int? = nil) async -> UIImage? {
        if let expectedGeneration, expectedGeneration != currentGeneration() { return nil }
        if directURL == nil, let img = image(for: bundleID) { return img }
        lock.lock()
        // 代次校验、去重查找与登记同锁，清缓存不能夹在中间留下过期登记或漏取消。
        let gen = generation
        if let expectedGeneration, expectedGeneration != gen { lock.unlock(); return nil }
        if let entry = inflight[bundleID] {
            lock.unlock()
            let img = await entry.task.value
            // 在途任务没用上本次直链（预载先行且当时 config 未到/直链已变更）：
            // 结果（哪怕成功）不是直链图标，补拉一次直链覆盖；代次已变则由递归入口作废。
            // 直链相同或本次无直链时直接用共享结果，失败也不立即重复下载（等下次出现重试）。
            if let directURL, entry.directURL != directURL {
                return await fetch(bundleID: bundleID, directURL: directURL,
                                   expectedGeneration: expectedGeneration)
            }
            return img
        }
        let entryID = UUID()
        let task = Task<UIImage?, Never> { [weak self] in
            guard let self else { return nil }
            let img = await self.download(bundleID: bundleID, directURL: directURL, generation: gen)
            // 按身份清理：只删自己这条登记。旧任务晚完成时若清后已有新任务，
            // 不误删新登记（旧代码靠代次比较，身份比较对同代次替换同样成立）。
            self.lock.lock()
            if self.inflight[bundleID]?.id == entryID { self.inflight[bundleID] = nil }
            self.lock.unlock()
            return img
        }
        inflight[bundleID] = InflightEntry(id: entryID, generation: gen, directURL: directURL, task: task)
        lock.unlock()
        return await task.value
    }

    /// 下载总尝试次数上限（含首次）：有限重试，绝不无限。
    private static let maxAttempts = 3

    /// 单次请求结果：瞬时失败（断网/超时/429/5xx）才值得退避重试，
    /// 永久失败（其余 4xx、非 HTTP、取消）立即放弃，避免无谓重拉。
    private enum RequestOutcome {
        case success(Data)
        case transientFailure
        case permanentFailure
    }

    private func requestData(_ url: URL) async -> RequestOutcome {
        do {
            let (data, resp) = try await URLSession.shared.data(from: url)
            guard let http = resp as? HTTPURLResponse else { return .permanentFailure }
            if http.statusCode == 200 { return .success(data) }
            if http.statusCode == 429 || (500...599).contains(http.statusCode) { return .transientFailure }
            return .permanentFailure
        } catch is CancellationError {
            return .permanentFailure
        } catch let error as URLError where error.code == .cancelled {
            return .permanentFailure
        } catch {
            // URLSession 抛出的均为 URLError 类网络错误，按瞬时失败处理。
            return .transientFailure
        }
    }

    /// 退避等待：attempt 0→约 1s、1→约 2s（指数退避 + 0~0.5s 抖动防齐射）。
    /// 取消（清缓存 cancel 在途任务）或代次已变时返回 false，调用方立即放弃重试。
    private func sleepBeforeRetry(attempt: Int, generation gen: Int) async -> Bool {
        let delay = Double(1 << attempt) + Double.random(in: 0...0.5)
        do {
            try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
        } catch {
            return false
        }
        return !Task.isCancelled && gen == currentGeneration()
    }

    /// 直链（热更新）+ lookup fallback，均在同一 inflight 任务内：
    /// 有限重试也在任务内，去重等待者共享同一轮重试，清缓存取消可中断退避。
    private func download(bundleID: String, directURL: String?, generation gen: Int) async -> UIImage? {
        if let directURL, let url = URL(string: directURL) {
            for attempt in 0..<Self.maxAttempts {
                if Task.isCancelled || gen != currentGeneration() { return nil }
                switch await requestData(url) {
                case .success(let data):
                    // 200 但不是图片：永久失败，fallback 到 iTunes Lookup。
                    guard let img = UIImage(data: data) else {
                        return await downloadLookup(bundleID: bundleID, generation: gen)
                    }
                    // 下载期间被清缓存：store 拒绝回填，且不 fallback 重新下载。
                    return store(img, data: data, key: bundleID, generation: gen) ? img : nil
                case .permanentFailure:
                    // 含取消：lookup 首轮检查会因取消/代次直接返回，不会重新下载。
                    return await downloadLookup(bundleID: bundleID, generation: gen)
                case .transientFailure:
                    if attempt + 1 < Self.maxAttempts {
                        guard await sleepBeforeRetry(attempt: attempt, generation: gen) else { return nil }
                    }
                    // 瞬时失败重试耗尽：落到下面 lookup fallback（与旧串行行为一致）。
                }
            }
        }
        return await downloadLookup(bundleID: bundleID, generation: gen)
    }

    private func downloadLookup(bundleID: String, generation gen: Int) async -> UIImage? {
        // 整轮（多区 lookup）有限重试：仅当本轮出现瞬时失败才退避重来，
        // 各区都明确查不到/永久失败则立即放弃，不做无谓重拉。
        for attempt in 0..<Self.maxAttempts {
            var sawTransientFailure = false
            // 先查中国区（国内 App），查不到再查美国区（国际 App）。
            for country in ["CN", "US", "HK", "TW", "JP"] {
                if Task.isCancelled || gen != currentGeneration() { return nil }
                switch await lookupArtwork(bundleID: bundleID, country: country) {
                case .transientFailure:
                    sawTransientFailure = true
                    continue
                case .notFound:
                    continue
                case .found(let artwork):
                    guard let url = URL(string: artwork) else { continue }
                    switch await requestData(url) {
                    case .success(let data):
                        // 200 但不是图片：换下一区 artwork，不重试同一 URL。
                        guard let img = UIImage(data: data) else { continue }
                        return store(img, data: data, key: bundleID, generation: gen) ? img : nil
                    case .transientFailure:
                        sawTransientFailure = true
                        continue
                    case .permanentFailure:
                        continue
                    }
                }
            }
            guard sawTransientFailure, attempt + 1 < Self.maxAttempts,
                  await sleepBeforeRetry(attempt: attempt, generation: gen) else { return nil }
        }
        return nil
    }

    private enum LookupOutcome {
        case found(String)
        /// 该区明确无此 App / 无 artwork：换区即可，不触发整轮重试。
        case notFound
        case transientFailure
    }

    private func lookupArtwork(bundleID: String, country: String) async -> LookupOutcome {
        var comps = URLComponents(string: "https://itunes.apple.com/lookup")!
        comps.queryItems = [URLQueryItem(name: "bundleId", value: bundleID),
                            URLQueryItem(name: "country", value: country)]
        guard let url = comps.url else { return .notFound }
        switch await requestData(url) {
        case .transientFailure:
            return .transientFailure
        case .permanentFailure:
            return .notFound
        case .success(let data):
            // 200 但解析不出结果结构：多为服务端临时异常，按瞬时失败处理。
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let results = json["results"] as? [[String: Any]] else { return .transientFailure }
            guard let first = results.first,
                  let artwork = (first["artworkUrl512"] as? String) ?? (first["artworkUrl100"] as? String)
            else { return .notFound }
            return .found(artwork)
        }
    }
}

/// 远程真实图标；加载中/失败显示占位 symbol。
struct RemoteAppIcon: View {
    let bundleID: String?
    var size: CGFloat = 62
    var placeholderSymbol: String = "app.fill"
    var tint: Color = .secondary
    var fallbackAsset: String? = nil
    @StateObject private var loader: AppIconLoader
    @AppStorage("snowEnabled") private var snowEnabled = true

    init(bundleID: String?, size: CGFloat = 62,
         placeholderSymbol: String = "app.fill", tint: Color = .secondary,
         fallbackAsset: String? = nil) {
        self.bundleID = bundleID
        self.size = size
        self.placeholderSymbol = placeholderSymbol
        self.tint = tint
        self.fallbackAsset = fallbackAsset
        _loader = StateObject(wrappedValue: AppIconLoader(bundleID: bundleID))
    }

    var body: some View {
        Group {
            if let img = loader.image {
                Image(uiImage: img).resizable().scaledToFill()
            } else if let fallbackAsset, UIImage(named: fallbackAsset) != nil {
                Image(fallbackAsset).resizable().scaledToFill()
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: size * 0.29, style: .continuous)
                        .fill(tint.opacity(0.12))
                    Image(systemName: placeholderSymbol)
                        .font(.system(size: size * 0.44, weight: .medium))
                        .foregroundStyle(tint)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.23, style: .continuous))
        .overlay(alignment: .topTrailing) {
            if snowEnabled && FestivalWindow.isActive(HotUpdateStore.shared.ui) { ChristmasHatView(size: size * 0.54).offset(x: size * 0.24, y: -size * 0.26) }
        }
        .accessibilityHidden(true)
        .onAppear { loader.load() }
        // 清缓存后已显示图标立即撤下（回占位），下次出现重新加载。
        // clear() 为 @MainActor 且同步 post，这里不加 receive(on:) 异步转发，
        // 保证复位发生在任何新一轮 load() 之前，不误杀清后新加载。
        .onReceive(NotificationCenter.default.publisher(for: AppIconCache.didClearNotification)) { _ in
            loader.resetAfterCacheClear()
        }
    }
}
