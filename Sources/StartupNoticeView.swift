import SwiftUI

/// 首次进入「使用提示」弹窗的原始样式，抽成共用组件：
/// 平安夜节日弹窗、热更新新公告弹窗都复用这一套（半透明遮罩 + 毛玻璃卡片 +
/// 圆形图标 + 标题/正文 + 整宽蓝色按钮），不再用系统 alert。
/// 只有启动须知带倒计时，其余弹窗 countdownSeconds = 0，按钮立即可点。
struct GlassNoticePopup: View {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    let systemImage: String
    let title: String
    let message: String
    let buttonTitle: String
    var countdownSeconds = 0
    /// 正文可能很长时（公告）限高滚动，短文案（须知/平安夜）保持原始固定排版。
    var messageScrollable = false
    var accessibilityIdentifier = "glassNoticePopup"
    var confirmAccessibilityIdentifier = "glassNoticePopupConfirm"
    let onConfirm: () -> Void
    @State private var remainingSeconds: Int
    /// 防重复确认：连点/VoiceOver 重复激活只触发一次 onConfirm，
    /// 避免启动弹窗串行队列被推进两次。
    @State private var hasConfirmed = false
    @AccessibilityFocusState private var isTitleFocused: Bool

    init(systemImage: String, title: String, message: String, buttonTitle: String,
         countdownSeconds: Int = 0, messageScrollable: Bool = false,
         accessibilityIdentifier: String = "glassNoticePopup",
         confirmAccessibilityIdentifier: String = "glassNoticePopupConfirm",
         onConfirm: @escaping () -> Void) {
        self.systemImage = systemImage
        self.title = title
        self.message = message
        self.buttonTitle = buttonTitle
        // 钳制到 0...3600：负数会让按钮看似可点却永远确认不了（卡死），
        // 超大值会让截止时间计算溢出。
        let clampedCountdown = min(max(countdownSeconds, 0), 3600)
        self.countdownSeconds = clampedCountdown
        self.messageScrollable = messageScrollable
        self.accessibilityIdentifier = accessibilityIdentifier
        self.confirmAccessibilityIdentifier = confirmAccessibilityIdentifier
        self.onConfirm = onConfirm
        _remainingSeconds = State(initialValue: clampedCountdown)
    }

    var body: some View {
        GeometryReader { geo in
        ZStack {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
                .accessibilityHidden(true)

            ScrollView {
            VStack(spacing: 20) {
                Image(systemName: systemImage)
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(GlassStyle.qqBlue)
                    .frame(width: 64, height: 64)
                    .background(GlassStyle.qqBlue.opacity(0.12), in: Circle())
                    .accessibilityHidden(true)

                Text(title)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($isTitleFocused)

                if messageScrollable {
                    ScrollView {
                        messageText
                    }
                    .frame(maxHeight: min(300, max(80, geo.size.height * 0.4)))
                    .scrollIndicators(.visible)
                } else {
                    messageText
                }

                Button {
                    // 同时校验倒计时与防重复，避免提前/重复触发确认动作。
                    guard remainingSeconds == 0, !hasConfirmed else { return }
                    hasConfirmed = true
                    onConfirm()
                } label: {
                    Text(remainingSeconds > 0 ? GL("\(buttonTitle)（\(remainingSeconds) 秒）") : buttonTitle)
                        .font(.headline)
                        .monospacedDigit()
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(
                            GlassStyle.qqBlue.opacity(remainingSeconds > 0 ? 0.4 : 1),
                            in: RoundedRectangle(cornerRadius: 16)
                        )
                }
                .buttonStyle(.plain)
                .disabled(remainingSeconds > 0 || hasConfirmed)
                .accessibilityIdentifier(confirmAccessibilityIdentifier)
            }
            .padding(26)
            .frame(maxWidth: 350)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28))
            .overlay {
                RoundedRectangle(cornerRadius: 28)
                    .stroke(.white.opacity(0.35), lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.18), radius: 28, y: 12)
            .padding(24)
            .frame(maxWidth: .infinity, minHeight: geo.size.height)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityIdentifier(accessibilityIdentifier)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        }
        .task(id: countdownSeconds) {
            isTitleFocused = true
            await countDown()
        }
        .onChange(of: [title, message]) { _, _ in
            hasConfirmed = false
        }
    }

    private var messageText: some View {
        Text(message)
            .font(.headline)
            .multilineTextAlignment(.center)
            .lineSpacing(6)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
    }

    @MainActor
    private func countDown() async {
        remainingSeconds = countdownSeconds
        guard countdownSeconds > 0 else { return }
        // 使用单调时钟和固定截止时间，避免系统时间调整与调度延迟影响倒计时限制。
        let clock = ContinuousClock()
        let startedAt = clock.now
        for elapsedSeconds in 1...countdownSeconds {
            do {
                try await clock.sleep(until: startedAt.advanced(by: .seconds(elapsedSeconds)))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            remainingSeconds = countdownSeconds - elapsedSeconds
        }
        guard !Task.isCancelled else { return }
        AccessibilityNotification.Announcement(buttonTitle).post()
    }
}

/// 首次进入弹窗（启动须知）：原始页面，样式与文案不变，仅改为复用 GlassNoticePopup。
struct StartupNoticeView: View {
    let onConfirm: () -> Void

    var body: some View {
        GlassNoticePopup(
            systemImage: "hand.raised.fill",
            title: GL("使用提示"),
            message: GL("严禁倒卖，谁倒卖死全家"),
            buttonTitle: GL("确定"),
            countdownSeconds: 10,
            accessibilityIdentifier: "startupNotice",
            confirmAccessibilityIdentifier: "startupNoticeConfirm",
            onConfirm: onConfirm
        )
    }
}
