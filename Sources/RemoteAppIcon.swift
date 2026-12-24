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
    private var started = false
    /// 清缓存代次：清理后在途加载结果作废，已显示图标立即撤下。
    private var loadGeneration = 0

    init(bundleID: String?) { self.bundleID = bundleID }

    /// 清理缓存时调用：撤下已显示图标并复位，下次 onAppear 重新加载。
    func resetAfterCacheClear() {
        loadGeneration += 1
        image = nil
        started = false
    }

    func load() {
        guard !started, let bundleID, !bundleID.isEmpty else { return }
        started = true
        let gen = loadGeneration
        if HotUpdateStore.shared.iconURL(for: bundleID) == nil, let cached = AppIconCache.shared.image(for: bundleID) { image = cached; return }
        if let cached = AppIconCache.shared.image(for: bundleID) { image = cached }
        Task {
            guard gen == loadGeneration else { return }
            // 热更新 config 的 iconURLs 优先（详情页图标可远程修复），失败再走 iTunes Lookup
            if let u = HotUpdateStore.shared.iconURL(for: bundleID),
               let img = await AppIconCache.shared.fetchDirect(urlString: u, cacheKey: bundleID) {
                if gen == loadGeneration { image = img }
                return
            }
            // 清缓存后不得 fallthrough 重新下载回填，等下次 onAppear。
            guard gen == loadGeneration else { return }
            if let img = await AppIconCache.shared.fetch(bundleID: bundleID), gen == loadGeneration { image = img }
        }
    }
}

final class AppIconCache: @unchecked Sendable {
    static let shared = AppIconCache()
    /// 清理完成通知：已显示的 RemoteAppIcon 据此撤下图标（loader 复位）。
    static let didClearNotification = Notification.Name("GlassAssistant.AppIconCacheDidClear")
    private let memory = NSCache<NSString, UIImage>()
    private let lock = NSLock()
    private var inflight: [String: Task<UIImage?, Never>] = [:]
    /// 清缓存代次（lock 保护）：清理前启动的下载/回填一律作废，不得复活缓存。
    private var generation = 0
    private func currentGeneration() -> Int {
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
        if let img = memory.object(forKey: bundleID as NSString) { return img }
        let gen = currentGeneration()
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
    func clear() {
        lock.lock()
        generation += 1
        let tasks = Array(inflight.values)
        inflight.removeAll()
        lock.unlock()
        tasks.forEach { $0.cancel() }
        memory.removeAllObjects()
        if let dir = diskDir { try? FileManager.default.removeItem(at: dir) }
        NotificationCenter.default.post(name: Self.didClearNotification, object: nil)
    }
    func preload(bundleIDs: [String]) {
        for id in bundleIDs where image(for: id) == nil {
            Task { _ = await fetch(bundleID: id) }
        }
    }

    func fetchDirect(urlString: String, cacheKey: String) async -> UIImage? {
        let gen = currentGeneration()
        guard let url = URL(string: urlString),
              let (data, resp) = try? await URLSession.shared.data(from: url),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let img = UIImage(data: data) else { return nil }
        // 下载期间被清缓存：不回填、不交回显示。
        return store(img, data: data, key: cacheKey, generation: gen) ? img : nil
    }
    func fetch(bundleID: String) async -> UIImage? {
        if let img = image(for: bundleID) { return img }
        lock.lock()
        // 代次与 inflight 登记同锁取，避免清缓存夹在中间留下过期登记。
        let gen = generation
        if let task = inflight[bundleID] { lock.unlock(); return await task.value }
        let task = Task<UIImage?, Never> { [weak self] in
            guard let self else { return nil }
            let img = await self.download(bundleID: bundleID, generation: gen)
            // 只清自己这一代的登记，别误删清缓存后新建的任务。
            self.lock.lock()
            if self.generation == gen { self.inflight[bundleID] = nil }
            self.lock.unlock()
            return img
        }
        inflight[bundleID] = task
        lock.unlock()
        return await task.value
    }

    private func download(bundleID: String, generation gen: Int) async -> UIImage? {
        // 先查中国区（国内 App），查不到再查美国区（国际 App）。
        for country in ["CN", "US", "HK", "TW", "JP"] {
            if Task.isCancelled || gen != currentGeneration() { return nil }
            guard let artwork = await lookupArtwork(bundleID: bundleID, country: country),
                  let url = URL(string: artwork),
                  let (data, resp) = try? await URLSession.shared.data(from: url),
                  (resp as? HTTPURLResponse)?.statusCode == 200,
                  let img = UIImage(data: data) else { continue }
            return store(img, data: data, key: bundleID, generation: gen) ? img : nil
        }
        return nil
    }

    private func lookupArtwork(bundleID: String, country: String) async -> String? {
        var comps = URLComponents(string: "https://itunes.apple.com/lookup")!
        comps.queryItems = [URLQueryItem(name: "bundleId", value: bundleID),
                            URLQueryItem(name: "country", value: country)]
        guard let url = comps.url,
              let (data, resp) = try? await URLSession.shared.data(from: url),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = json["results"] as? [[String: Any]],
              let first = results.first else { return nil }
        return (first["artworkUrl512"] as? String) ?? (first["artworkUrl100"] as? String)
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
        .onReceive(NotificationCenter.default.publisher(for: AppIconCache.didClearNotification)
            .receive(on: DispatchQueue.main)) { _ in loader.resetAfterCacheClear() }
    }
}
