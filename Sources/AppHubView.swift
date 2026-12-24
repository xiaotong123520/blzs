import SwiftUI

struct AppHubView: View {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    @ObservedObject var registry: AppRegistry
    @State private var showAbout = false
    @State private var showSettings = false
    @State private var expandedGroups: [String: Bool] = [:]
    @State private var searchText = ""
    @ObservedObject private var hot = HotUpdateStore.shared

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "2.4.0"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    if hot.ui?.showHero ?? true { hero }
                    statCards
                    if hot.ui?.showGlassPreview ?? true {
                        NeteaseStyleGlassCard(title: hot.ui?.glassPreviewTitle ?? "晚风寄语",
                                              subtitle: hot.ui?.glassPreviewText ?? "毛玻璃效果已适配 · 侧边栏与悬浮窗正常")
                    }
                    if hot.config?.features?.showAnnouncementOnHome ?? false,
                       let a = hot.config?.announcement {
                        GlassCard { Text(a).font(.footnote).foregroundStyle(.secondary) }
                    }
                    if searchText.isEmpty {
                    // 全部配置化：分组顺序/标题/显隐/抽屉/默认展开都走热更新 config
                    ForEach(orderedGroupConfigs, id: \.id) { cfg in
                        if cfg.visible ?? true { renderGroup(cfg) }
                    }
                    } else { searchResults }
                    if hot.ui?.showNotice ?? true {
                    GlassCard {
                        Label(hot.ui?.noticeTitle ?? GL("操作前，先退出目标 App"), systemImage: "app.badge.checkmark")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                        Text(hot.ui?.noticeText ?? GL("完成设置后，重新打开对应应用即可。每个应用的设置单独管理。"))
                            .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
                    }
                    }
                    Text(hot.ui?.footerText ?? GL("玻璃助手 \(appVersion) · 基于 WCDuoGlass"))
                        .font(.system(size: 10)).foregroundStyle(.tertiary).padding(.bottom, 12)
                }.padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 20)
            }
            .background(GlassBackground(tint: GlassStyle.qqBlue))
            .navigationTitle(hot.ui?.appTitle ?? GL("玻璃助手"))
            .searchable(text: $searchText, prompt: GL("搜索应用"))
            .toolbar {
                if hot.config?.features?.showSettings ?? true {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel(GL("设置"))
                        .accessibilityIdentifier("appSettingsButton")
                }
                }
                if hot.config?.features?.showAbout ?? true {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showAbout = true } label: { Image(systemName: "info.circle") }
                        .accessibilityLabel(GL("关于玻璃助手"))
                }
                }
            }
            .sheet(isPresented: $showAbout) { aboutSheet }
            .sheet(isPresented: $showSettings) { LanguageSettingsView() }
            .task {
                AppIconCache.shared.preload(bundleIDs: registry.modules.map(\.id) + ["com.netease.cloudmusic"])
                await hot.refresh()
            }
        }
    }


    // MARK: - 热更新配置驱动（分组/顺序/显隐/抽屉/精选/文案）
    private var orderedGroupConfigs: [RemoteConfig.GroupConfig] {
        let defaults: [RemoteConfig.GroupConfig] = [
            .init(id: "verified", title: GL("已适配"), subtitle: GL("已验证正式键"), visible: true, drawer: true, defaultExpanded: false, order: 0),
            .init(id: "system", title: GL("系统"), subtitle: GL("全局开关"), visible: true, drawer: false, defaultExpanded: true, order: 1),
            .init(id: "experiment", title: GL("实验适配"), subtitle: GL("二级分组 · 热更新方案"), visible: true, drawer: false, defaultExpanded: true, order: 2),
        ]
        var merged = defaults
        for cfg in hot.ui?.groups ?? [] {
            if let i = merged.firstIndex(where: { $0.id == cfg.id }) {
                var m = merged[i]
                if let v = cfg.title { m.title = v }
                if let v = cfg.subtitle { m.subtitle = v }
                if let v = cfg.visible { m.visible = v }
                if let v = cfg.drawer { m.drawer = v }
                if let v = cfg.defaultExpanded { m.defaultExpanded = v }
                if let v = cfg.order { m.order = v }
                merged[i] = m
            } else { merged.append(cfg) }
        }
        return merged.sorted { ($0.order ?? 99) < ($1.order ?? 99) }
    }
    private func groupKind(_ id: String) -> GlassModuleGroup? {
        switch id { case "verified": return .verified; case "system": return .system; case "experiment": return .experiment; default: return nil }
    }
    private func sortedModules(_ group: GlassModuleGroup) -> [GlassAppModule] {
        let hidden = Set(hot.ui?.hiddenBundleIDs ?? [])
        let pinned = hot.ui?.pinnedBundleIDs ?? []
        let order = hot.ui?.moduleOrder ?? []
        return registry.modules.filter { $0.group == group && !hidden.contains($0.id) && (hot.moduleOverride($0.id)?.visible ?? true) }
            .enumerated().sorted { a, b in
                let pa = pinned.firstIndex(of: a.element.id) ?? Int.max
                let pb = pinned.firstIndex(of: b.element.id) ?? Int.max
                if pa != pb { return pa < pb }
                let oa = order.firstIndex(of: a.element.id) ?? Int.max
                let ob = order.firstIndex(of: b.element.id) ?? Int.max
                if oa != ob { return oa < ob }
                return a.offset < b.offset
            }.map(\.element)
    }
    @ViewBuilder private func renderGroup(_ cfg: RemoteConfig.GroupConfig) -> some View {
        if let kind = groupKind(cfg.id) {
            let modules = sortedModules(kind)
            let count = cfg.id == "experiment" ? ProbeCatalog.apps.count + HotUpdateStore.shared.extraProbeApps.count : modules.count
            let expanded = expandedGroups[cfg.id] ?? cfg.defaultExpanded ?? false
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(cfg.title ?? cfg.id).font(.title3.bold())
                    Spacer()
                    manageGlassButton
                }.padding(.horizontal, 4)
                VStack(alignment: .leading, spacing: 12) {
                    Button {
                        withAnimation(.smooth) { expandedGroups[cfg.id] = !expanded }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: cfg.id == "experiment" ? "flask.fill" : cfg.id == "system" ? "gearshape.fill" : "checkmark.seal.fill")
                                .font(.title3).foregroundStyle(GlassStyle.qqBlue)
                                .frame(width: 44, height: 44)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(cfg.title ?? cfg.id).font(.headline).foregroundStyle(.primary)
                                    Text(GL("\(count) 个")).font(.caption).foregroundStyle(.secondary)
                                    if cfg.id == "experiment" {
                                        Text("BETA").font(.system(size: 9, weight: .bold)).foregroundStyle(.orange)
                                            .padding(.horizontal, 6).padding(.vertical, 2)
                                            .background(Color.orange.opacity(0.14), in: Capsule())
                                    }
                                }
                                Text(cfg.subtitle ?? "").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(expanded ? GL("展开中") : GL("已收起")).font(.caption).foregroundStyle(.secondary)
                            Image(systemName: "chevron.down").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                                .rotationEffect(.degrees(expanded ? 180 : 0))
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    if expanded {
                        Divider()
                        ForEach(modules) { module in
                            NavigationLink { module.makeDestination() } label: { appItemRow(module, groupID: cfg.id) }
                                .buttonStyle(.plain)
                        }
                        if cfg.id == "experiment" { featuredCards }
                        Button(GL("收起分组")) { withAnimation(.smooth) { expandedGroups[cfg.id] = false } }
                            .font(.caption.weight(.semibold))
                    }
                }
                .padding(16)
                .neteaseGlass(cornerRadius: 22)
            }
        }
    }
    @ViewBuilder private var manageGlassButton: some View {
        if #available(iOS 26.0, *) {
            Button(GL("管理玻璃")) { showSettings = true }.buttonStyle(.glass).font(.caption.weight(.semibold))
        } else {
            Button(GL("管理玻璃")) { showSettings = true }.buttonStyle(.bordered).font(.caption.weight(.semibold))
        }
    }
    // 顶部统计卡：真实数据（已适配/实验适配/全部应用），GlassEffectContainer 融合
    @ViewBuilder private var statCards: some View {
        let verified = sortedModules(.verified).count
        let experiment = ProbeCatalog.apps.count + HotUpdateStore.shared.extraProbeApps.count
        let cards = HStack(spacing: 12) {
            statCard(title: GL("已适配"), value: verified, symbol: "checkmark.seal.fill", tint: .green)
            statCard(title: GL("实验适配"), value: experiment, symbol: "flask.fill", tint: .orange)
            statCard(title: GL("全部应用"), value: verified + experiment, symbol: "square.grid.2x2.fill", tint: GlassStyle.qqBlue)
        }
        if #available(iOS 26.0, *) { GlassEffectContainer { cards } } else { cards }
    }
    private func statCard(title: String, value: Int, symbol: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol).foregroundStyle(tint)
            Text("\(value)").font(.title2.bold())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(14)
            .neteaseGlass(cornerRadius: 18, interactive: true)
    }
    @ViewBuilder private var searchResults: some View {
        let q = searchText.lowercased()
        let mods = registry.modules.filter {
            (hot.moduleOverride($0.id)?.title ?? $0.title).lowercased().contains(q) || $0.id.lowercased().contains(q)
        }
        let apps = ProbeCatalog.allApps.filter { $0.name.lowercased().contains(q) || ($0.bundleID ?? "").lowercased().contains(q) }
        VStack(alignment: .leading, spacing: 12) {
            sectionHeader(title: GL("搜索结果"), subtitle: searchText, count: mods.count + apps.count)
            ForEach(mods) { module in
                NavigationLink { module.makeDestination() } label: { appItemRow(module, groupID: "verified") }.buttonStyle(.plain)
            }
            ForEach(apps.prefix(30)) { app in
                NavigationLink { ProbeAppDetailView(app: app, model: ProbeModuleModel()).tint(ProbeModuleModel.tint) } label: {
                    GlassCard {
                        HStack(spacing: 12) {
                            RemoteAppIcon(bundleID: app.bundleID, size: 48, placeholderSymbol: "app.fill", tint: .secondary)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(app.name).font(.headline).foregroundStyle(.primary)
                                Text(app.bundleID ?? "").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            statusCapsule(experiment: true)
                        }
                    }
                }.buttonStyle(.plain)
            }
            if mods.isEmpty && apps.isEmpty { Text(GL("没有找到应用")).foregroundStyle(.secondary) }
        }
    }
    private func statusCapsule(experiment: Bool) -> some View {
        Text(experiment ? GL("实验中") : GL("可体验"))
            .font(.system(size: 10, weight: .bold)).foregroundStyle(experiment ? .orange : .green)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background((experiment ? Color.orange : Color.green).opacity(0.14), in: Capsule())
    }
    // AppItemRow：真实图标/名称/分类/状态/描述/标签/查看详情跳转
    private func appItemRow(_ module: GlassAppModule, groupID: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                moduleIcon(module, size: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text(hot.moduleOverride(module.id)?.title ?? GLText(module.title)).font(.headline).foregroundStyle(.primary)
                    Text(groupID == "experiment" ? GL("实验适配") : groupID == "system" ? GL("系统") : GL("已适配"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                statusCapsule(experiment: groupID == "experiment")
            }
            Text(hot.moduleOverride(module.id)?.subtitle ?? GLText(module.subtitle))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            FlowTags(tags: hot.moduleOverride(module.id)?.capabilities ?? module.capabilities, tint: module.tint)
            detailGlassLabel
        }.padding(14).neteaseGlass(cornerRadius: 16, interactive: true)
    }
    @ViewBuilder private var detailGlassLabel: some View {
        if #available(iOS 26.0, *) {
            Text(GL("查看详情")).font(.caption.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 7)
                .glassEffect(.regular.interactive(), in: .capsule)
        } else {
            Text(GL("查看详情")).font(.caption.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 7)
                .background(.ultraThinMaterial, in: Capsule())
        }
    }
    @ViewBuilder private func moduleIcon(_ module: GlassAppModule, size: CGFloat) -> some View {
        if module.id.contains(".") && !module.id.hasPrefix("probe.") && !module.id.hasPrefix("system.") {
            RemoteAppIcon(bundleID: module.id, size: size, placeholderSymbol: module.symbol, tint: module.tint,
                          fallbackAsset: { if case .asset(let n) = module.iconStyle { return n }; return nil }())
        } else {
            switch module.iconStyle {
            case .asset(let name): NativeAppIcon(name: name, size: size)
            case .xBrand: XBrandIcon(size: size)
            case .symbol:
                ZStack {
                    RoundedRectangle(cornerRadius: 12).fill(module.tint.opacity(0.12)).frame(width: size, height: size)
                    Image(systemName: module.symbol).font(.system(size: size * 0.44)).foregroundStyle(module.tint.gradient)
                }
            }
        }
    }
    @ViewBuilder private var featuredCards: some View {
        ForEach(hot.ui?.featuredBundleIDs ?? ["com.netease.cloudmusic"], id: \.self) { bid in
            if let app = ProbeCatalog.apps.first(where: { $0.bundleID == bid }) {
                NavigationLink {
                    ProbeAppDetailView(app: app, model: ProbeModuleModel()).tint(ProbeModuleModel.tint)
                } label: { featuredCard(app) }.buttonStyle(.plain)
            }
        }
    }
    private func featuredCard(_ app: ProbeApp) -> some View {
        GlassCard {
            HStack(spacing: 14) {
                RemoteAppIcon(bundleID: app.bundleID ?? "", placeholderSymbol: "music.note",
                              tint: Color(red: 0.85, green: 0.10, blue: 0.15))
                VStack(alignment: .leading, spacing: 6) {
                    Text(hot.scheme(for: app.bundleID)?.name ?? app.name)
                        .font(.system(size: 23, weight: .bold, design: .rounded)).foregroundStyle(.primary)
                    Text(hot.scheme(for: app.bundleID)?.note ?? GL("未实现液态，方案走热更新 config 更新"))
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            GlassCapabilityBadges(capabilities: ["未实现液态", "热更新方案", "实验写入"],
                                  tint: Color(red: 0.85, green: 0.10, blue: 0.15)).padding(.top, 3)
        }
    }

    private func sectionHeader(title: String, subtitle: String, count: Int) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.title3.bold())
            Text(subtitle).font(.caption).foregroundStyle(.secondary)
            Spacer()
            Text(GL("\(count) 个应用")).font(.caption).foregroundStyle(.secondary)
        }.padding(.horizontal, 4)
    }

    private func groupSection(title: String, subtitle: String, modules: [GlassAppModule]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader(title: title, subtitle: subtitle, count: modules.count)
            ForEach(modules) { module in
                NavigationLink { module.makeDestination() } label: { moduleCard(module) }
                    .buttonStyle(.plain)
            }
        }
    }

    // 抽屉分组：点标题行折叠/展开，默认收起，展开后显示全部卡片
    private func drawerSection<Extra: View>(title: String, subtitle: String, modules: [GlassAppModule],
                               count: Int? = nil, expanded: Binding<Bool>,
                               @ViewBuilder extra: () -> Extra = { EmptyView() }) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Button {
                withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
                    expanded.wrappedValue.toggle()
                }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(title).font(.title3.bold()).foregroundStyle(.primary)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Text(GL("\(count ?? modules.count) 个应用")).font(.caption).foregroundStyle(.secondary)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(expanded.wrappedValue ? 180 : 0))
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(.primary.opacity(0.06)))
                }
                .padding(.horizontal, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(GL(expanded.wrappedValue ? "收起\(title)分组" : "展开\(title)分组"))
            .accessibilityValue(GL(expanded.wrappedValue ? "已展开" : "已收起"))
            if expanded.wrappedValue {
                ForEach(modules) { module in
                    NavigationLink { module.makeDestination() } label: { moduleCard(module) }
                        .buttonStyle(.plain)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
                extra()
            }
        }
    }

    private var hero: some View {
        VStack(spacing: 16) {
            GlassModuleIcon(symbol: "square.stack.3d.up.fill", tint: GlassStyle.qqBlue)
            VStack(spacing: 8) {
                Text(hot.ui?.heroTitle ?? GL("多一点通透")).font(.system(size: 29, weight: .bold, design: .rounded))
                Text(hot.ui?.heroSubtitle ?? GL("为熟悉的应用，开启液态玻璃"))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                Image(systemName: "person.crop.circle").foregroundStyle(GlassStyle.qqBlue)
                Text(GL("各应用独立管理"))
                Circle().frame(width: 3, height: 3).padding(.horizontal, 5)
                Image(systemName: "arrow.uturn.backward").foregroundStyle(GlassStyle.weChatGreen)
                Text(GL("支持恢复设置"))
            }.font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity).padding(.top, 12).padding(.bottom, 8)
    }

    private func moduleCard(_ module: GlassAppModule) -> some View {
        GlassCard {
            HStack(spacing: 14) {
                if module.id.contains(".") && !module.id.hasPrefix("probe.") && !module.id.hasPrefix("system.") {
                    RemoteAppIcon(bundleID: module.id, placeholderSymbol: module.symbol, tint: module.tint,
                                  fallbackAsset: { if case .asset(let n) = module.iconStyle { return n }; return nil }())
                } else {
                switch module.iconStyle {
                case .asset(let name):
                    NativeAppIcon(name: name)
                case .xBrand:
                    XBrandIcon(size: 62)
                case .symbol:
                    ZStack {
                        RoundedRectangle(cornerRadius: 18).fill(module.tint.opacity(0.12)).frame(width: 62, height: 62)
                        Image(systemName: module.symbol).font(.system(size: 27, weight: .medium))
                            .foregroundStyle(module.tint.gradient)
                    }
                }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(hot.moduleOverride(module.id)?.title ?? GLText(module.title)).font(.system(size: 23, weight: .bold, design: .rounded)).foregroundStyle(.primary)
                    Text(hot.moduleOverride(module.id)?.subtitle ?? GLText(module.subtitle)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            GlassCapabilityBadges(capabilities: hot.moduleOverride(module.id)?.capabilities ?? module.capabilities, tint: module.tint)
                .padding(.top, 3)
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(GL("打开\(GLText(module.title))的液态玻璃设置"))
    }

    private var aboutSheet: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent(GL("名称"), value: GL("玻璃助手"))
                    LabeledContent(GL("作者"), value: "\(hot.config?.author?.name ?? "Tong") · 微信 \(hot.config?.author?.wechat ?? "CintaLt")")
                    LabeledContent(GL("版本"), value: appVersion)
                    Text(GL("各应用的开关与备份分别管理。QQ 资源只在缺失时补齐。B 站国内版与国际版会自动读取配置状态，点击开关后才写入。"))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section(GL("安装与权限")) {
                    Text(GL("侧载重签时请保留原有 App Groups 权限，worse_query 可直接使用；缺少 App Group 时自动尝试 hotd0g。覆盖升级时使用与上一版相同的签名身份及应用标识，以保留备份。"))
                        .font(.footnote).foregroundStyle(.secondary)
                    Text(GL("hotd0g 不要求专用权限，但签名里的 application-identifier 应与实际 Bundle ID 一致；iOS 18 和 iOS 27 通常还需要一枚本地 FileProvider 书签，可在任一应用的“连接与签名设置”里选择“我的 iPhone”文件夹完成。"))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if hot.config?.features?.showHotUpdate ?? true { HotUpdateSection() }
                Section(GL("开源许可")) {
                    Link(destination: URL(string: hot.config?.author?.repoURL ?? "https://github.com/xiaotong123520/blzs")!) { Text("玻璃助手 · 作者 \(hot.config?.author?.name ?? "Tong") · 微信 \(hot.config?.author?.wechat ?? "CintaLt")").foregroundStyle(.blue) }
                    Link(GL("WCDuoGlass · 上游项目"), destination: URL(string: "https://github.com/PIE-xu/WCDuoGlass")!)
                    Link(GL("WBDuoGlass · 作者 QQ1828848182"), destination: URL(string: "https://github.com/QQ1828848182/WBDuoGlass")!)
                    Link(GL("WQ Files · hotd0g 接入参考"), destination: URL(string: "https://github.com/kolbicz/WQFiles")!)
                    Link(GL("hotd0g · 作者 Simon Münch (lostfnm)"), destination: URL(string: "https://github.com/lostfnm/hotd0g")!)
                    Link(GL("GlassForSlabs · 小红书/企业微信/大众点评/YouTube 移植来源"), destination: URL(string: "https://github.com/VincentGan260/GlassForSlabs")!)
                    Link(GL("LiquidGlassHelper · 微博反向键参考"), destination: URL(string: "https://github.com/zhosix/LiquidGlassHelper")!)
                    Link(GL("Facet / Samae · 系统 Solarium 三键出处"), destination: URL(string: "https://github.com/huami1314/Facet")!)
                    Text(GL("GPL-3.0-or-later。微博实验键来自作者 QQ1828848182 的 WBDuoGlass 仓库。worse_query 原样保留；hotd0g 接入适配自 WQ Files。源代码与本版 IPA 一同提供。"))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }.navigationTitle(GL("关于")).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(GL("完成")) { showAbout = false } } }
        }
    }
}
