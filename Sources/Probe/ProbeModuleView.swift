import SwiftUI
import Combine

// 实验键探测界面：App 列表（搜索）→ 详情（只读扫描、命中翻转、自定义键、还原最近备份）。
// 全程明示「探测模式：无公开已验证键，命中才写，未命中不写猜测键」。

private struct ProbeReply: Sendable {
    var scan: ProbeScanResult?
    var backup: ProbeBackupInfo?
    var message = ""
    var error = ""
}

@MainActor
final class ProbeModuleModel: ObservableObject {
    static let tint = Color(red: 0.55, green: 0.36, blue: 0.96)
    @Published var busy = false
    @Published var error = ""
    @Published var message = ""
    @Published var log = ""
    /// 当前详情 App 的扫描结果；切换 App 时由详情页 reset 清空，避免串话。
    @Published var scan: ProbeScanResult?
    @Published var latestBackup: ProbeBackupInfo?
    private var currentAppID = ""

    func prepare(app: ProbeApp) {
        guard currentAppID != app.id else { return }
        currentAppID = app.id
        scan = nil
        error = ""
        message = ""
        latestBackup = ProbeStore().latestBackup(app: app)
    }

    func runScan(app: ProbeApp) async {
        guard !busy, app.canProbe else { return }
        busy = true
        defer { busy = false }
        error = ""
        message = ""
        let reply = await GlassWorker.shared.run {
            do { return ProbeReply(scan: try ProbeStore().scan(app: app)) }
            catch { return ProbeReply(error: error.localizedDescription) }
        }
        if let result = reply.scan {
            scan = result
            message = result.hits.isEmpty
                ? GL("扫描完成：未发现命中关键词的键。可试下方实验模式自写候选键（未保证生效）。")
                : GL("扫描完成：命中 \(result.hits.count) 条，其中可翻转 \(result.hits.filter(\.isWritable).count) 条。")
            append(message)
        }
        applyError(reply.error)
    }

    func toggle(app: ProbeApp, hit: ProbeHit) async {
        guard !busy, let container = scan?.container else { return }
        busy = true
        defer { busy = false }
        error = ""
        message = ""
        let reply = await GlassWorker.shared.run {
            let store = ProbeStore()
            do {
                let text = try store.toggle(app: app, container: container, hit: hit)
                return ProbeReply(scan: try? store.scan(app: app),
                                  backup: store.latestBackup(app: app), message: text)
            } catch {
                return ProbeReply(scan: try? store.scan(app: app),
                                  backup: store.latestBackup(app: app),
                                  error: error.localizedDescription)
            }
        }
        apply(reply, app: app)
    }

    func writeCustom(app: ProbeApp, relativePath: String, keyName: String, value: ProbeCustomValue) async {
        guard !busy, app.canProbe else { return }
        busy = true
        defer { busy = false }
        error = ""
        message = ""
        let container = scan?.container
        let reply = await GlassWorker.shared.run {
            let store = ProbeStore()
            do {
                let text = try store.writeCustom(app: app, container: container,
                                                 relativePath: relativePath, keyName: keyName, value: value)
                return ProbeReply(scan: try? store.scan(app: app),
                                  backup: store.latestBackup(app: app), message: text)
            } catch {
                return ProbeReply(backup: store.latestBackup(app: app),
                                  error: error.localizedDescription)
            }
        }
        apply(reply, app: app)
    }

    func applyExperiment(app: ProbeApp) async {
        guard !busy, app.canProbe else { return }
        busy = true
        defer { busy = false }
        error = ""
        message = ""
        let container = scan?.container
        let reply = await GlassWorker.shared.run {
            let store = ProbeStore()
            do {
                let text = try store.applyExperiment(app: app, container: container)
                return ProbeReply(scan: try? store.scan(app: app),
                                  backup: store.latestBackup(app: app), message: text)
            } catch {
                return ProbeReply(backup: store.latestBackup(app: app),
                                  error: error.localizedDescription)
            }
        }
        apply(reply, app: app)
    }

    func repairFloatingPlayer(app: ProbeApp) async {
        guard !busy, app.canProbe else { return }
        busy = true
        defer { busy = false }
        error = ""
        message = ""
        let container = scan?.container
        let reply = await GlassWorker.shared.run {
            let store = ProbeStore()
            do {
                let text = try store.repairFloatingPlayer(app: app, container: container)
                return ProbeReply(scan: try? store.scan(app: app),
                                  backup: store.latestBackup(app: app), message: text)
            } catch {
                return ProbeReply(backup: store.latestBackup(app: app),
                                  error: error.localizedDescription)
            }
        }
        apply(reply, app: app)
    }

    func restoreLatest(app: ProbeApp) async {
        guard !busy, app.canProbe else { return }
        busy = true
        defer { busy = false }
        error = ""
        message = ""
        let reply = await GlassWorker.shared.run {
            let store = ProbeStore()
            do {
                let text = try store.restoreLatest(app: app)
                return ProbeReply(scan: try? store.scan(app: app),
                                  backup: store.latestBackup(app: app), message: text)
            } catch {
                return ProbeReply(backup: store.latestBackup(app: app),
                                  error: error.localizedDescription)
            }
        }
        apply(reply, app: app)
    }

    private func apply(_ reply: ProbeReply, app: ProbeApp) {
        if currentAppID == app.id {
            if let result = reply.scan { scan = result }
            latestBackup = reply.backup
            message = reply.message
        }
        append(reply.message)
        applyError(reply.error)
    }

    private func applyError(_ text: String) {
        guard !text.isEmpty else { return }
        error = text
        append(text)
    }

    private func append(_ text: String) {
        guard !text.isEmpty else { return }
        log += "[" + DateFormatter.localizedString(from: .now, dateStyle: .none, timeStyle: .medium) + "] " + text + "\n"
    }
}

struct ProbeModuleView: View {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    @StateObject private var model = ProbeModuleModel()
    @State private var searchText = ""
    @State private var showLog = false
    @State private var showConnection = false
    @State private var expandedGroups: [String: Bool] = [:]
    private let tint = ProbeModuleModel.tint

    private var filteredApps: [ProbeApp] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !query.isEmpty else { return ProbeCatalog.allApps }
        return ProbeCatalog.allApps.filter {
            $0.name.lowercased().contains(query) || ($0.bundleID?.lowercased().contains(query) ?? false)
        }
    }

    // 已知分类按固定顺序；远程 category 覆盖出的未知分类不能静默消失，
    // 用其原名补进列表（排在「其他」之前，首次出现顺序）。
    private var orderedCategories: [String] {
        var result = ProbeCatalog.categoryOrder
        for app in filteredApps
        where !ProbeCatalog.verifiedApps.contains(where: { $0.bundleID == app.bundleID }) {
            let category = ProbeCatalog.category(of: app)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let name = category.isEmpty ? "其他" : category
            if !result.contains(name) {
                result.insert(name, at: max(result.count - 1, 0))
            }
        }
        return result
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                GlassFeatureHero(icon: "", title: GL("实验键探测"),
                                 subtitle: ProbeCatalog.disclaimer, tint: tint,
                                 tags: [GL("只读扫描"), GL("命中才写"), GL("写前备份")],
                                 items: [(GL("扫描"), "magnifyingglass"), (GL("翻转"), "switch.2"), (GL("还原"), "arrow.uturn.backward")])
                GlassCard {
                    Label(ProbeCatalog.disclaimer, systemImage: "exclamationmark.magnifyingglass")
                        .font(.subheadline.weight(.semibold))
                    Text(GL("以下共 \(ProbeCatalog.allApps.count) 个 App：其中 \(ProbeCatalog.verifiedApps.count) 个已适配（有公开已验证键），其余 \(ProbeCatalog.allApps.count - ProbeCatalog.verifiedApps.count) 个没有公开已验证的液态玻璃实验键。本模式只读扫描其 Library/Preferences 与 Documents 浅层 plist/JSON 中键名含 liquid/glass/solarium/foldable/duo/redesign/adaptive_layout/tabbar 等关键词的条目；命中布尔或 \"true\"/\"false\" 字符串才可翻转，写前完整备份、写后回读校验、失败自动回滚。未命中可进入详情用实验模式自动生成候选键写入偏好（纯猜测、未保证生效，备份可还原）。"))
                        .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
                    Text(GL("内置仅探测的 \(ProbeCatalog.apps.count) 个中，\(ProbeCatalog.probeableCount) 个已有 Bundle ID 可扫描（常识待核的会明示并在定位时校验容器标识），\(ProbeCatalog.unverifiedCount) 个 Bundle ID 待核实，核实前不可扫描。"))
                        .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
                }
                searchField
                // 分组：已适配（已验证正式键）/ 实验适配（自写方案，全软件）
                groupSection(title: GL("已适配"),
                             apps: filteredApps.filter { app in ProbeCatalog.verifiedApps.contains { $0.bundleID == app.bundleID } })
                // 二级分组：实验适配内按分类再分
                ForEach(orderedCategories, id: \.self) { category in
                    groupSection(title: GL("实验适配 · \(category)"),
                                 apps: filteredApps.filter { app in
                                     let raw = ProbeCatalog.category(of: app)
                                         .trimmingCharacters(in: .whitespacesAndNewlines)
                                     return !ProbeCatalog.verifiedApps.contains { $0.bundleID == app.bundleID }
                                         && (raw.isEmpty ? "其他" : raw) == category
                                 })
                }
                if filteredApps.isEmpty {
                    Text(GL("没有匹配的 App")).font(.subheadline).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity).padding(.vertical, 18)
                }
                VStack(spacing: 10) {
                    Button { showConnection = true } label: {
                        Label(GL("连接与签名设置"), systemImage: "slider.horizontal.3").font(.footnote)
                    }
                    Text(GL("基于 WCDuoGlass · GPL-3.0-or-later · 作者 Tong · 微信 CintaLt")).font(.system(size: 10)).foregroundStyle(.tertiary)
                }.padding(.top, 4)
            }.padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 30)
        }
        .background(GlassBackground(tint: tint))
        .navigationTitle(GL("实验键探测")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showLog = true } label: { Image(systemName: "text.alignleft") }
                    .accessibilityLabel(GL("操作日志"))
            }
        }
        .sheet(isPresented: $showLog) { ModuleLogSheet(title: GL("操作日志"), log: model.log) }
        .sheet(isPresented: $showConnection) { connectionSheet }
    }

    @ViewBuilder
    private func groupSection(title: String, apps: [ProbeApp]) -> some View {
        // 所有分组都做抽屉：点标题折叠/展开，默认展开好找，搜索时强制展开。
        if !apps.isEmpty {
            let searching = !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            let expanded = searching || (expandedGroups[title] ?? false) // 二级分组默认全收起，搜索时才展开
            Button {
                withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
                    expandedGroups[title] = !expanded
                }
            } label: {
                HStack(spacing: 8) {
                    Text(title).font(.title3.weight(.bold)).foregroundStyle(.primary)
                    Text("\(apps.count)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold)).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(.primary.opacity(0.06)))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, 6)
            .accessibilityLabel(GL(expanded ? "收起\(title)分组" : "展开\(title)分组"))
            if expanded {
                ForEach(apps) { app in
                    NavigationLink {
                        ProbeAppDetailView(app: app, model: model)
                    } label: {
                        appRow(app)
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField(GL("搜索 App 名称或 Bundle ID"), text: $searchText)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            if !searchText.isEmpty {
                Button { searchText = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .foregroundStyle(.secondary).accessibilityLabel(GL("清除搜索"))
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .background(Color(.secondarySystemGroupedBackground).opacity(0.94), in: RoundedRectangle(cornerRadius: 16))
    }

    private func appRow(_ app: ProbeApp) -> some View {
        // 与首页一致的大卡片：真实图标 + 大标题 + 说明 + 能力标签
        GlassCard {
            HStack(spacing: 14) {
                RemoteAppIcon(bundleID: app.bundleID, placeholderSymbol: "magnifyingglass",
                              tint: app.canProbe ? tint : Color.secondary)
                VStack(alignment: .leading, spacing: 6) {
                    Text(app.name).font(.system(size: 23, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                    Text(GL("为这个应用强行写入液态玻璃实验"))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            HStack(spacing: 6) {
                badge(ProbeCatalog.verifiedApps.contains { $0.bundleID == app.bundleID } ? GL("已适配") : GL("实验适配"), color: .green)
                badge(GL("强行写入"), color: .orange)
                badge(GL("只读扫描"), color: tint)
                badge(GL("备份还原"), color: tint)
                if let label = app.priority.label { badge(label, color: tint) }
                if !app.canProbe { badge(GL("不可扫描"), color: .secondary) }
            }.padding(.top, 3)
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(GL("打开\(app.name)的实验键探测"))
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text).font(.system(size: 10, weight: .semibold)).foregroundStyle(color)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(color.opacity(0.1), in: Capsule())
    }

    private var connectionSheet: some View {
        NavigationStack {
            Form { SandboxAccessSection() }
                .navigationTitle(GL("连接设置")).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(GL("完成")) { showConnection = false } } }
        }
    }
}

struct ProbeAppDetailView: View {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    let app: ProbeApp
    @ObservedObject var model: ProbeModuleModel
    @State private var showConnection = false
    @State private var expandedGroups: [String: Bool] = [:]
    @State private var confirmRestore = false
    @State private var confirmCustom = false
    @State private var confirmExperiment = false
    @State private var customPath = ""
    @State private var customKey = ""
    @State private var customKind = 0 // 0 布尔，1 字符串，2 数字
    @State private var customBool = true
    @State private var customText = ""
    private let tint = ProbeModuleModel.tint

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if !model.error.isEmpty { GlassNotice(message: model.error, isError: true) }
                else if !model.message.isEmpty { GlassNotice(message: model.message, isError: false) }
                headerCard
                if app.canProbe {
                    scanCard
                    if let scan = model.scan { hitsCard(scan) }
                    experimentCard
                    customCard
                    backupCard
                }
                GlassCard {
                    Label(GL("操作前，请从后台完全退出 \(app.name)"), systemImage: "app.badge.checkmark")
                        .font(.subheadline.weight(.semibold))
                    Text(GL("写入后重新打开 \(app.name) 查看效果。命中键也可能被服务端同步写回，或键存在但客户端未实现对应渲染——探测结果不保证外观变化。"))
                        .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
                    Divider()
                    Button { showConnection = true } label: {
                        Label(GL("连接与签名设置"), systemImage: "slider.horizontal.3").font(.footnote)
                    }.disabled(model.busy)
                }
                Text(GL("基于 WCDuoGlass · GPL-3.0-or-later · 作者 Tong · 微信 CintaLt"))
                    .font(.system(size: 10)).foregroundStyle(.tertiary)
                    .padding(.top, 4)
            }.padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 30)
        }
        .background(GlassBackground(tint: tint))
        .navigationTitle(app.name).navigationBarTitleDisplayMode(.inline)
        .onAppear { model.prepare(app: app) }
        .sheet(isPresented: $showConnection) {
            NavigationStack {
                Form { SandboxAccessSection() }
                    .navigationTitle(GL("连接设置")).navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(GL("完成")) { showConnection = false } } }
            }
        }
        .confirmationDialog(Text(GL("还原最近备份？")), isPresented: $confirmRestore, titleVisibility: .visible) {
            Button(GL("还原"), role: .destructive) { Task { await model.restoreLatest(app: app) } }
            Button(GL("取消"), role: .cancel) {}
        } message: {
            Text(GL("将把最近一次备份的原文件写回 \(app.name) 容器；还原前会自动快照当前文件。"))
        }
        .confirmationDialog(Text(GL("写入实验候选键？")), isPresented: $confirmExperiment, titleVisibility: .visible) {
            Button(GL("备份后写入实验键")) { Task { await model.applyExperiment(app: app) } }
            Button(GL("取消"), role: .cancel) {}
        } message: {
            Text(GL("实验模式：自动生成 \(ProbeStore.experimentKeys(for: app.bundleID ?? "").count) 个常见命名候选键（liquid_glass / solarium 等）写入 \(app.name) 偏好。纯猜测、实验未保证生效；写前完整备份，可用「还原最近备份」撤销。"))
        }
        .confirmationDialog(Text(GL("写入自定义键？")), isPresented: $confirmCustom, titleVisibility: .visible) {
            Button(GL("备份后写入")) {
                if let value = customValue {
                    Task {
                        await model.writeCustom(app: app, relativePath: customPath,
                                                keyName: customKey, value: value)
                    }
                }
            }
            Button(GL("取消"), role: .cancel) {}
        } message: {
            Text(GL("将先完整备份原文件，再写入 \(customKey) = \(customValue?.display ?? "")，写后回读校验，失败自动回滚。"))
        }
    }

    private var headerCard: some View {
        GlassCard {
            GlassFeatureHeading(title: app.name, subtitle: ProbeCatalog.disclaimer,
                                symbol: "exclamationmark.magnifyingglass", tint: tint)
            LabeledContent("Bundle ID", value: app.bundleID ?? GL("待核实"))
                .font(.footnote.monospaced())
            Text(app.bundleIDSource.label).font(.caption).foregroundStyle(.secondary)
            if let label = app.priority.label {
                Text(label).font(.caption.weight(.semibold)).foregroundStyle(tint)
            }
            Divider()
            Text(app.scanHint).font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
            if let scheme = HotUpdateStore.shared.scheme(for: app.bundleID) {
                Divider()
                Label(GL("热更新方案\(scheme.status == "verified" ? "（已验证）" : "（实验，未保证生效）")"),
                      systemImage: "arrow.triangle.2.circlepath").font(.footnote.weight(.semibold))
                if let note = scheme.note { Text(note).font(.footnote).foregroundStyle(.secondary).lineSpacing(4) }
                Text(GL("方案键 \((scheme.keys ?? []).count) 个，改仓库 config.json 即可热更新，不用重装。"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !app.canProbe {
                Text(GL("该 App 的 Bundle ID 在调研中标注待核实，未填猜测值。核实（iTunes lookup 或真机容器枚举）并补入目录前，不扫描、不写入。"))
                    .font(.footnote).foregroundStyle(.orange).lineSpacing(4)
            }
        }
    }

    private var scanCard: some View {
        GlassCard {
            GlassFeatureHeading(title: GL("只读扫描"), subtitle: GL("Library/Preferences 与 Documents 浅层 plist/JSON"),
                                symbol: "magnifyingglass", tint: tint)
            Text(GL("关键词：liquid / glass / solarium / foldable / duo / redesign / adaptive_layout / tabbar / tab_bar / ios26 / ios27（键名包含匹配，大小写不敏感）。限深度与文件大小，跳过缓存等重型目录；扫描只读，不修改任何文件。"))
                .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
            Button {
                Task { await model.runScan(app: app) }
            } label: {
                if model.busy {
                    HStack(spacing: 8) { ProgressView(); Text(GL("正在处理…")) }
                        .frame(maxWidth: .infinity)
                } else {
                    Label(model.scan == nil ? GL("开始扫描") : GL("重新扫描"), systemImage: "magnifyingglass")
                        .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.borderedProminent).disabled(model.busy)
            .accessibilityIdentifier("probe.scan")
            if let scan = model.scan {
                Text(GL("已扫文件 \(scan.filesScanned) 个，跳过 \(scan.filesSkipped) 个，解析失败 \(scan.parseFailures) 个\(scan.truncated ? "，结果已截断" : "")。"))
                    .font(.caption).foregroundStyle(.secondary)
                Text(scan.container).font(.caption2.monospaced()).foregroundStyle(.tertiary)
                    .textSelection(.enabled)
            }
        }
    }

    private func hitsCard(_ scan: ProbeScanResult) -> some View {
        GlassCard {
            GlassFeatureHeading(title: GL("扫描结果"), subtitle: GL("命中 \(scan.hits.count) 条 · 可翻转 \(scan.hits.filter(\.isWritable).count) 条"),
                                symbol: "list.bullet.rectangle", tint: tint)
            if scan.hits.isEmpty {
                Text(GL("未发现命中关键词的键。可用下方实验模式自写候选键，或自定义键入口手动写入。"))
                    .font(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
            } else {
                ForEach(sortedHits(scan.hits)) { hit in
                    hitRow(hit)
                    if hit.id != sortedHits(scan.hits).last?.id { Divider() }
                }
            }
        }
    }

    // NEAB：网易云实验名关键词置顶标红、只读、不展示账号类值
    private var isNEAB: Bool { app.bundleID == "com.netease.cloudmusic" }
    private func isExperimentName(_ hit: ProbeHit) -> Bool {
        let k = hit.displayKeyPath.lowercased()
        return ["liquid", "glass", "solarium", "duo", "redesign", "tabbar", "tab_bar", "experiment", "_ab", "abtest", "ios26", "ios27"].contains { k.contains($0) }
    }
    private func sortedHits(_ hits: [ProbeHit]) -> [ProbeHit] {
        guard isNEAB else { return hits }
        return hits.sorted { isExperimentName($0) && !isExperimentName($1) }
    }
    private func maskedPreview(_ hit: ProbeHit) -> String {
        guard isNEAB else { return hit.preview }
        let v = hit.preview
        if v.contains("@") || v.filter(\.isNumber).count >= 8 { return "（已隐藏）" }
        return v
    }
    private func hitRow(_ hit: ProbeHit) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(hit.displayKeyPath).font(.footnote.weight(.semibold).monospaced())
                        .foregroundStyle(isNEAB && isExperimentName(hit) ? Color.red : Color.primary)
                        .textSelection(.enabled)
                    Text(hit.relativePath).font(.caption2.monospaced()).foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    Text(GL("\(hit.kind.label) · 当前值 \(maskedPreview(hit))"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if !isNEAB, hit.isWritable, let value = hit.boolValue {
                    Toggle("", isOn: Binding(
                        get: { value },
                        set: { _ in Task { await model.toggle(app: app, hit: hit) } }
                    ))
                    .labelsHidden().disabled(model.busy)
                    .accessibilityLabel(GL("翻转 \(hit.displayKeyPath)"))
                }
            }
            if !hit.isWritable {
                Text(GL("非布尔类型，只展示不写入。")).font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 4)
    }

    private var experimentCard: some View {
        GlassCard {
            GlassFeatureHeading(title: GL("实验模式（自写候选键）"), subtitle: GL("无实证键时自己生成实验"),
                                symbol: "flask", tint: .orange)
            Text(GL("没有液态玻璃的 App，自己提交代码写实验：自动生成 \(ProbeStore.experimentKeys(for: app.bundleID ?? "").count) 个候选键（liquid_glass、liquidGlassEnabled、solarium、glass_tabbar、ios26_redesign 等常见命名）写入 \(app.name) 的 Library/Preferences 偏好，全部为 true。实验未保证生效——键名对不上或客户端未实现渲染时无变化。写前完整备份、写后回读校验、失败自动回滚，可用下方「还原最近备份」撤销。"))
                .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
            Button { confirmExperiment = true } label: {
                Label(GL("写入实验候选键"), systemImage: "flask").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).tint(.orange).disabled(model.busy)
            .accessibilityIdentifier("probe.experiment")
            Text(GL("底部播放栏点不开？多半是底栏/重设计/Solarium 冲突键的玻璃层盖住悬浮播放栏。点下面只删冲突键、保留其它实验键，不是整文件还原；今后对网易云等悬浮播放栏 App 写入时自动排除冲突键。"))
                .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
            Button { Task { await model.repairFloatingPlayer(app: app) } } label: {
                Label(GL("修复底部播放栏点不开"), systemImage: "wrench.and.screwdriver").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered).disabled(model.busy)
            .accessibilityIdentifier("probe.repairPlayer")
        }
    }

    private var customValue: ProbeCustomValue? {
        switch customKind {
        case 0: return .bool(customBool)
        case 1: return .string(customText)
        default:
            guard let number = Double(customText.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
            return .number(number)
        }
    }

    private var customReady: Bool {
        !customPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !customKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && customValue != nil
    }

    private var customCard: some View {
        GlassCard {
            GlassFeatureHeading(title: GL("自定义键"), subtitle: GL("手填相对路径 + 键名 + 值，同样备份后写"),
                                symbol: "keyboard", tint: tint)
            Text(GL("路径只允许 Library/Preferences/ 或 Documents/ 下已存在的 .plist/.json；键名先按顶层完整键名匹配，否则按点分路径逐层找。已有值类型不匹配时拒绝写入。"))
                .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
            TextField(GL("相对路径，如 Library/Preferences/xxx.plist"), text: $customPath)
                .font(.footnote.monospaced()).textInputAutocapitalization(.never).autocorrectionDisabled()
                .padding(10).background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
            TextField(GL("键名，如 ios_liquid_glass_enable"), text: $customKey)
                .font(.footnote.monospaced()).textInputAutocapitalization(.never).autocorrectionDisabled()
                .padding(10).background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
            Picker(GL("值类型"), selection: $customKind) {
                Text(GL("布尔")).tag(0)
                Text(GL("字符串")).tag(1)
                Text(GL("数字")).tag(2)
            }.pickerStyle(.segmented)
            if customKind == 0 {
                Toggle(GL("值（true / false）"), isOn: $customBool).font(.subheadline)
            } else {
                TextField(customKind == 1 ? GL("字符串值") : GL("数字值"), text: $customText)
                    .font(.footnote.monospaced()).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .keyboardType(customKind == 2 ? .decimalPad : .default)
                    .padding(10).background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
            }
            Button { confirmCustom = true } label: {
                Label(GL("备份后写入自定义键"), systemImage: "square.and.pencil").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered).disabled(model.busy || !customReady)
            .accessibilityIdentifier("probe.customWrite")
        }
    }

    private var backupCard: some View {
        GlassCard {
            GlassFeatureHeading(title: GL("备份与还原"), subtitle: GL("Documents/Backups/Probe/"),
                                symbol: "arrow.uturn.backward", tint: tint)
            if let backup = model.latestBackup {
                Text(GL("最近备份：\(backup.directoryName)"))
                    .font(.footnote.monospaced()).textSelection(.enabled)
                Text(backup.relativePath).font(.caption.monospaced()).foregroundStyle(.secondary)
                if !backup.summary.isEmpty {
                    Text(backup.summary).font(.caption).foregroundStyle(.secondary)
                }
                if let date = backup.date {
                    Text(DateFormatter.localizedString(from: date, dateStyle: .medium, timeStyle: .medium))
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text(GL("还没有探测备份。每次翻转或自定义写入前都会先完整备份原文件。"))
                    .font(.footnote).foregroundStyle(.secondary).lineSpacing(4)
            }
            Button { confirmRestore = true } label: {
                Label(GL("还原最近备份"), systemImage: "arrow.uturn.backward").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderless)
            .disabled(model.busy || model.latestBackup == nil)
            .accessibilityIdentifier("probe.restore")
        }
    }
}
