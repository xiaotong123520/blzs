import SwiftUI

struct AppHubView: View {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    @ObservedObject var registry: AppRegistry
    /// 启动须知是否已确认（App 传入）。未确认时首页弹窗全部排队，不与须知抢呈现层。
    let startupNoticeAcknowledged: Bool
    @State private var showAbout = false
    @State private var showSettings = false
    @State private var expandedGroups: [String: Bool] = [:]
    @ObservedObject private var hot = HotUpdateStore.shared
    @AppStorage("snowEnabled") private var snowEnabled = true
    @State private var showChristmas = false
    // 启动弹窗串行队列：启动须知 → 平安夜弹窗 → 新公告弹窗 → 换图标系统弹窗，逐个错开，
    // 避免自绘弹窗与 setAlternateIconName 的系统弹窗同抢呈现层互相吞掉。
    // 平安夜/新公告都复用首次进入须知的 GlassNoticePopup 样式，不用系统 alert。
    @State private var christmasScheduled = false
    @State private var christmasResolved = false // 已点掉，或判定本次不该弹
    @State private var christmasAttempts = 0
    @State private var pendingIconApply = false // 换图标请求已排队，等平安夜/公告弹窗先走完
    @State private var iconApplyScheduled = false
    @State private var christmasShownYear: Int?
    // 新公告：热更新 announcement 内容变了才弹一次，已读按内容 hash 记（同文案
    // 仅 version 变不重弹）。等首次 refresh 完成再判定，避免先弹缓存旧公告、
    // refresh 回来新公告又弹一次；换图标同样等这一级走完再放行。
    @State private var showAnnouncement = false
    @State private var announcementScheduled = false
    @State private var shownAnnouncementText: String? // 弹窗显示时的文案快照
    @State private var shownAnnouncementHash: String?
    @State private var hotRefreshFinished = false
    private static let announcementReadKey = "announcementLastReadHash"
    /// 内容 hash（FNV-1a 64 位，跨启动稳定；只作已读标记，不作安全用途）。
    private static func announcementContentHash(_ text: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        return String(hash, radix: 16)
    }
    // 已弹标记按年存（如 christmasShownOnce_2026），每年圣诞各弹一次；
    // 旧无年份 key 只认 2026 年（它就是 2026 年置的），今年不重复弹、明年不受它挡。
    private static let christmasShownLegacyKey = "christmasShownOnceV292"
    private static let christmasShownLegacyYear = 2026
    private static func christmasShownKey(year: Int) -> String { "christmasShownOnce_\(year)" }
    private static func christmasAlreadyShown(year: Int) -> Bool {
        UserDefaults.standard.bool(forKey: christmasShownKey(year: year))
            || (year == christmasShownLegacyYear
                && UserDefaults.standard.bool(forKey: christmasShownLegacyKey))
    }

    private var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "2.4.0"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    if hot.ui?.showHero ?? true { hero }
                    if hot.config?.features?.showAnnouncementOnHome ?? false,
                       let a = hot.config?.announcement {
                        GlassCard { Text(a).font(.footnote).foregroundStyle(.secondary) }
                    }
                    // 全部配置化：分组顺序/标题/显隐/抽屉/默认展开都走热更新 config
                    ForEach(orderedGroupConfigs, id: \.id) { cfg in
                        if cfg.visible ?? true { renderGroup(cfg) }
                    }
                    if hot.ui?.showNotice ?? true {
                    GlassCard {
                        Label(hot.ui?.noticeTitle ?? GL("操作前，先退出目标 App"), systemImage: "app.badge.checkmark")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                        Text(hot.ui?.noticeText ?? GL("完成设置后，重新打开对应应用即可。每个应用的设置单独管理。"))
                            .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
                    }
                    }
                    VStack(spacing: 4) {
                        Text(hot.ui?.footerText ?? GL("玻璃助手 \(appVersion) · 基于 WCDuoGlass"))
                            .font(.system(size: 10)).foregroundStyle(.tertiary)
                        if hot.ui?.footerText == nil {
                            Text(GL("玻璃助手 · 作者 Tong · 微信 CintaLt"))
                                .font(.system(size: 10)).foregroundStyle(.tertiary)
                        }
                    }.padding(.bottom, 12)
                }.padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 20)
            }
            .background(GlassBackground(tint: GlassStyle.qqBlue))
            .overlay { if snowEnabled && FestivalWindow.isActive(hot.ui) { SnowfallView() } }
            // 平安夜/新公告弹窗是 NavigationStack 上的 GlassNoticePopup overlay
            // （首次进入须知同款样式），不再用系统 alert，见 body 末尾。
            .onAppear {
                // 不再直接换图标/弹平安夜：先排队，由 advanceLaunchPopups 串行推进
                // （须知确认 → 平安夜弹窗点掉 → 新公告点掉 → 才换图标弹系统弹窗）。
                reopenChristmasIfDue()
                requestIconApply()
            }
            .onChange(of: startupNoticeAcknowledged) { _, acknowledged in
                if acknowledged { advanceLaunchPopups() }
            }
            .onChange(of: showChristmas) { _, showing in
                guard !showing, !christmasResolved else { return }
                // 弹窗关闭：点「好」已置已弹标记 → 本次完成，放行换图标；
                // 没置标记就关闭 = 呈现被吞，未消耗这次，重新排队重试（advance 内限次）。
                if let year = christmasShownYear, Self.christmasAlreadyShown(year: year) {
                    christmasResolved = true
                }
                advanceLaunchPopups()
            }
            .onChange(of: showAbout) { _, showing in if !showing { advanceLaunchPopups() } }
            .onChange(of: showSettings) { _, showing in if !showing { advanceLaunchPopups() } }
            // 热更新公告变了（或关于页手动检查出新公告）：走串行队列弹一次；
            // sheet 打开时 advance 会先等，关 sheet 时由上面的 onChange 再推进。
            .onChange(of: hot.config?.announcement) { _, _ in advanceLaunchPopups() }
            .navigationTitle(hot.ui?.appTitle ?? GL("玻璃助手"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { snowEnabled.toggle() } label: { Image(systemName: snowEnabled ? "snowflake" : "snowflake.slash") }
                        .accessibilityLabel(GL("下雪特效开关"))
                }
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
                // 首次 refresh 完成（成功或失败都算）后才判定新公告：
                // 成功看远程新文案，失败看缓存文案，都只弹一次。
                hotRefreshFinished = true
                // 热更新后图标目标可能变，但仍走串行队列：平安夜/公告弹窗、须知未走完时
                // 只排队不直接换，避免系统弹窗抢在它们前面把它吞掉。
                requestIconApply()
            }
        }
        // 平安夜/新公告弹窗：复用首次进入须知弹窗 GlassNoticePopup 的原始样式，
        // 全屏遮罩盖住首页（含工具栏），点按钮才走下一级串行队列。
        .overlay {
            if showChristmas {
                GlassNoticePopup(
                    systemImage: "snowflake",
                    title: GL("平安夜快乐"),
                    message: GL("玻璃助手 · 作者 Tong · 微信 CintaLt"),
                    buttonTitle: GL("好"),
                    accessibilityIdentifier: "christmasPopup",
                    confirmAccessibilityIdentifier: "christmasPopupConfirm"
                ) {
                    // 点掉才置已弹：弹窗没真正显示/没点掉前不消耗这一次。
                    // 用弹窗排期那年的 key（弹窗跨年才点掉也不误记到下一年），顺手清掉旧 key。
                    let year = christmasShownYear ?? Calendar.current.component(.year, from: Date())
                    UserDefaults.standard.set(true, forKey: Self.christmasShownKey(year: year))
                    UserDefaults.standard.removeObject(forKey: Self.christmasShownLegacyKey)
                    showChristmas = false // onChange 据已弹标记放行公告/换图标
                }
            } else if showAnnouncement, let text = shownAnnouncementText {
                GlassNoticePopup(
                    systemImage: "megaphone.fill",
                    title: GL("新公告"),
                    message: text,
                    buttonTitle: GL("确定"),
                    messageScrollable: true,
                    accessibilityIdentifier: "announcementPopup",
                    confirmAccessibilityIdentifier: "announcementPopupConfirm"
                ) {
                    // 点掉才记已读（按显示快照的 hash，期间远程再变也不误记新文案）。
                    if let hash = shownAnnouncementHash {
                        UserDefaults.standard.set(hash, forKey: Self.announcementReadKey)
                    }
                    showAnnouncement = false
                    shownAnnouncementText = nil
                    shownAnnouncementHash = nil
                    advanceLaunchPopups()
                }
            }
        }
    }


    // MARK: - 启动弹窗串行队列（启动须知 → 平安夜弹窗 → 新公告弹窗 → 换图标系统弹窗）
    /// 今天该弹平安夜弹窗时返回年份，否则 nil（非 12/24、25，或今年已点掉）。
    private var christmasDueYear: Int? {
        let cal = Calendar.current; let now = Date()
        let y = cal.component(.year, from: now)
        let m = cal.component(.month, from: now); let d = cal.component(.day, from: now)
        guard m == 12 && (d == 24 || d == 25), !Self.christmasAlreadyShown(year: y) else { return nil }
        return y
    }
    /// 有未读新公告时返回文案与内容 hash，否则 nil（首次 refresh 未完成、
    /// 公告为空、或该文案已点掉过）。内容变了 hash 就变，自动再弹一次。
    private var dueAnnouncement: (text: String, hash: String)? {
        guard hotRefreshFinished, let raw = hot.config?.announcement else { return nil }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let hash = Self.announcementContentHash(text)
        guard UserDefaults.standard.string(forKey: Self.announcementReadKey) != hash else { return nil }
        return (text, hash)
    }
    private func requestIconApply() {
        pendingIconApply = true
        advanceLaunchPopups()
    }
    /// 首页每次出现时若平安夜弹窗已到期未弹，重新打开这一级队列
    /// （如 23 日开着 App 跨到 24 日再回首页；已点掉则 christmasDueYear 为 nil 不重开）。
    private func reopenChristmasIfDue() {
        guard christmasDueYear != nil, !showChristmas, !christmasScheduled else { return }
        christmasResolved = false
        christmasAttempts = 0
    }
    /// 串行推进：须知未确认 / sheet 打开时一律等待（确认、关 sheet 时由 onChange 再推进）；
    /// 平安夜、新公告弹窗未走完前换图标只排队，点掉后延迟 0.6s 等弹窗收起才换，
    /// 系统弹窗因此永远排在它们之后，不会把它们吞掉。
    private func advanceLaunchPopups() {
        guard startupNoticeAcknowledged, !showAbout, !showSettings else { return }
        if !christmasResolved {
            guard !showChristmas, !christmasScheduled else { return }
            // 不该弹、或本次启动已被吞满 3 次：放行下一级（已弹标记未置，
            // 下次启动/回首页仍会再弹，不消耗这次）。
            guard christmasDueYear != nil, christmasAttempts < 3 else {
                christmasResolved = true
                advanceLaunchPopups()
                return
            }
            christmasScheduled = true
            christmasAttempts += 1
            // 等首页出现稳定后再弹，避免启动瞬间弹窗被吞；被吞重试时多等一会儿。
            DispatchQueue.main.asyncAfter(deadline: .now() + (christmasAttempts == 1 ? 0.6 : 1.0)) {
                christmasScheduled = false
                // 触发时复查全部闸门：延迟期间可能打开了 sheet 等，变了就重新排队。
                guard startupNoticeAcknowledged, !showAbout, !showSettings,
                      !showChristmas, !christmasResolved else { advanceLaunchPopups(); return }
                guard let year = christmasDueYear else {
                    christmasResolved = true
                    advanceLaunchPopups()
                    return
                }
                christmasShownYear = year
                showChristmas = true
            }
            return
        }
        // 新公告一级：正在弹/已排期就等点掉；有未读公告先弹它，换图标继续排队。
        // 首次 refresh 未完成时 dueAnnouncement 为 nil，但换图标也要等（见下），
        // 免得系统弹窗抢在新公告前面；refresh 完成时 .task 会再推进队列。
        if showAnnouncement || announcementScheduled { return }
        if let due = dueAnnouncement {
            announcementScheduled = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                announcementScheduled = false
                // 触发时复查全部闸门与公告是否仍未读/未变，变了就重新排队判定。
                guard startupNoticeAcknowledged, !showAbout, !showSettings,
                      christmasResolved, !showChristmas, !showAnnouncement,
                      let current = dueAnnouncement, current.hash == due.hash
                else { advanceLaunchPopups(); return }
                shownAnnouncementText = current.text
                shownAnnouncementHash = current.hash
                showAnnouncement = true
            }
            return
        }
        guard pendingIconApply, !iconApplyScheduled, !showChristmas,
              !showAnnouncement, hotRefreshFinished else { return }
        iconApplyScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            iconApplyScheduled = false
            guard startupNoticeAcknowledged, !showAbout, !showSettings,
                  christmasResolved, !showChristmas, !showAnnouncement,
                  dueAnnouncement == nil else { advanceLaunchPopups(); return }
            pendingIconApply = false
            ChristmasAppIcon.apply(ui: hot.ui)
        }
    }

    // MARK: - 热更新配置驱动（分组/顺序/显隐/抽屉/精选/文案）
    private var orderedGroupConfigs: [RemoteConfig.GroupConfig] {
        let defaults: [RemoteConfig.GroupConfig] = [
            .init(id: "verified", title: GL("已适配"), subtitle: GL("已验证正式键"), visible: true, drawer: true, defaultExpanded: false, order: 0),
            .init(id: "system", title: GL("系统"), subtitle: GL("全局开关"), visible: true, drawer: true, defaultExpanded: true, order: 1),
            .init(id: "experiment", title: GL("实验适配"), subtitle: GL("二级分组 · 热更新方案"), visible: true, drawer: true, defaultExpanded: true, order: 2),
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
            let count = cfg.id == "experiment" ? ProbeCatalog.allApps.count : modules.count
            if cfg.drawer ?? false {
                drawerSection(title: cfg.title ?? cfg.id, subtitle: cfg.subtitle ?? "", modules: modules,
                              count: count, expanded: Binding(
                                get: { expandedGroups[cfg.id] ?? cfg.defaultExpanded ?? false },
                                set: { expandedGroups[cfg.id] = $0 }),
                              extra: { if cfg.id == "experiment" { featuredCards } })
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    sectionHeader(title: cfg.title ?? cfg.id, subtitle: cfg.subtitle ?? "", count: count)
                    ForEach(modules) { module in
                        NavigationLink { module.makeDestination() } label: { moduleCard(module) }.buttonStyle(.plain)
                    }
                    if cfg.id == "experiment" { featuredCards }
                }
            }
        } else {
            // 未知远程分组不能静默消失：用其 title（空则归「其他」）照常渲染；
            // appSchemes 里 group 指向该 id 的原生模块/探测 App 一并列出，无成员也显示标题行。
            let rawTitle = cfg.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let heading = rawTitle.isEmpty ? GL("其他") : rawTitle
            let modules = assignedModules(toGroupID: cfg.id)
            let probeApps = assignedProbeApps(toGroupID: cfg.id)
            if cfg.drawer ?? true {
                drawerSection(title: heading, subtitle: cfg.subtitle ?? "", modules: modules,
                              count: modules.count + probeApps.count, expanded: Binding(
                                get: { expandedGroups[cfg.id] ?? cfg.defaultExpanded ?? false },
                                set: { expandedGroups[cfg.id] = $0 }),
                              extra: { probeCards(probeApps) })
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    sectionHeader(title: heading, subtitle: cfg.subtitle ?? "",
                                  count: modules.count + probeApps.count)
                    ForEach(modules) { module in
                        NavigationLink { module.makeDestination() } label: { moduleCard(module) }.buttonStyle(.plain)
                    }
                    probeCards(probeApps)
                }
            }
        }
    }
    private func assignedModules(toGroupID id: String) -> [GlassAppModule] {
        let hidden = Set(hot.ui?.hiddenBundleIDs ?? [])
        let key = id.trimmingCharacters(in: .whitespacesAndNewlines)
        return registry.modules.filter {
            hot.scheme(for: $0.id)?.group?.trimmingCharacters(in: .whitespacesAndNewlines) == key
                && !hidden.contains($0.id) && (hot.moduleOverride($0.id)?.visible ?? true)
        }
    }
    private func assignedProbeApps(toGroupID id: String) -> [ProbeApp] {
        let hidden = Set(hot.ui?.hiddenBundleIDs ?? [])
        let key = id.trimmingCharacters(in: .whitespacesAndNewlines)
        let nativeIDs = Set(assignedModules(toGroupID: id).map(\.id))
        return ProbeCatalog.allApps.filter { app in
            guard let bid = app.bundleID, !hidden.contains(bid), !nativeIDs.contains(bid) else { return false }
            return hot.scheme(for: bid)?.group?.trimmingCharacters(in: .whitespacesAndNewlines) == key
                && (hot.moduleOverride(bid)?.visible ?? true)
        }
    }
    @ViewBuilder private func probeCards(_ apps: [ProbeApp]) -> some View {
        ForEach(apps) { app in
            NavigationLink {
                ProbeAppDetailView(app: app, model: ProbeModuleModel()).tint(ProbeModuleModel.tint)
            } label: { featuredCard(app) }.buttonStyle(.plain)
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
                    Text(hot.moduleOverride(module.id)?.subtitle ?? (module.id == "probe.experiment-keys" ? GL("\(ProbeCatalog.allApps.count) 个 App 二级分组，强行写入适配所有软件") : GLText(module.subtitle))).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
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
