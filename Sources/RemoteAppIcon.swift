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

    init(bundleID: String?) { self.bundleID = bundleID }

    func load() {
        guard !started, let bundleID, !bundleID.isEmpty else { return }
        started = true
        if HotUpdateStore.shared.iconURL(for: bundleID) == nil, let cached = AppIconCache.shared.image(for: bundleID) { image = cached; return }
        if let cached = AppIconCache.shared.image(for: bundleID) { image = cached }
        Task {
            // 热更新 config 的 iconURLs 优先（详情页图标可远程修复），失败再走 iTunes Lookup
            if let u = HotUpdateStore.shared.iconURL(for: bundleID),
               let img = await AppIconCache.shared.fetchDirect(urlString: u, cacheKey: bundleID) { image = img; return }
            if let img = await AppIconCache.shared.fetch(bundleID: bundleID) { image = img }
        }
    }
}

final class AppIconCache: @unchecked Sendable {
    static let shared = AppIconCache()
    private let memory = NSCache<NSString, UIImage>()
    private let lock = NSLock()
    private var inflight: [String: Task<UIImage?, Never>] = [:]

    private var diskDir: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("AppIcons", isDirectory: true)
    }
    private func diskURL(_ bundleID: String) -> URL? {
        diskDir?.appendingPathComponent(bundleID.replacingOccurrences(of: "/", with: "_") + ".png")
    }

    func image(for bundleID: String) -> UIImage? {
        if let img = memory.object(forKey: bundleID as NSString) { return img }
        if let url = diskURL(bundleID), let data = try? Data(contentsOf: url),
           let img = UIImage(data: data) {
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
    func clear() {
        memory.removeAllObjects()
        if let dir = diskDir { try? FileManager.default.removeItem(at: dir) }
    }
    func preload(bundleIDs: [String]) {
        for id in bundleIDs where image(for: id) == nil {
            Task { _ = await fetch(bundleID: id) }
        }
    }

    func fetchDirect(urlString: String, cacheKey: String) async -> UIImage? {
        guard let url = URL(string: urlString),
              let (data, resp) = try? await URLSession.shared.data(from: url),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let img = UIImage(data: data) else { return nil }
        memory.setObject(img, forKey: cacheKey as NSString)
        if let dir = diskDir, let file = diskURL(cacheKey) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
        return img
    }
    func fetch(bundleID: String) async -> UIImage? {
        if let img = image(for: bundleID) { return img }
        lock.lock()
        if let task = inflight[bundleID] { lock.unlock(); return await task.value }
        let task = Task<UIImage?, Never> { [weak self] in
            guard let self else { return nil }
            let img = await self.download(bundleID: bundleID)
            self.lock.lock(); self.inflight[bundleID] = nil; self.lock.unlock()
            return img
        }
        inflight[bundleID] = task
        lock.unlock()
        return await task.value
    }

    private func download(bundleID: String) async -> UIImage? {
        // 先查中国区（国内 App），查不到再查美国区（国际 App）。
        for country in ["CN", "US", "HK", "TW", "JP"] {
            guard let artwork = await lookupArtwork(bundleID: bundleID, country: country),
                  let url = URL(string: artwork),
                  let (data, resp) = try? await URLSession.shared.data(from: url),
                  (resp as? HTTPURLResponse)?.statusCode == 200,
                  let img = UIImage(data: data) else { continue }
            memory.setObject(img, forKey: bundleID as NSString)
            if let dir = diskDir, let file = diskURL(bundleID) {
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try? data.write(to: file, options: .atomic)
            }
            return img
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
    }
}
