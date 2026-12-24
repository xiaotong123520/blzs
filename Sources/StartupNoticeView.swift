import SwiftUI

struct StartupNoticeView: View {
    @ObservedObject private var languageSettings = AppLanguageSettings.shared
    let onConfirm: () -> Void
    @State private var remainingSeconds = 10

    var body: some View {
        ZStack {
            Color.black.opacity(0.35)
                .ignoresSafeArea()

            VStack(spacing: 20) {
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(GlassStyle.qqBlue)
                    .frame(width: 64, height: 64)
                    .background(GlassStyle.qqBlue.opacity(0.12), in: Circle())
                    .accessibilityHidden(true)

                Text(GL("使用提示"))
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)

                Text(GL("严禁倒卖，谁倒卖死全家"))
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .lineSpacing(6)
                    .fixedSize(horizontal: false, vertical: true)

                Button {
                    // 同时校验倒计时，避免提前触发确认动作。
                    guard remainingSeconds == 0 else { return }
                    onConfirm()
                } label: {
                    Text(remainingSeconds > 0 ? GL("确定（\(remainingSeconds) 秒）") : GL("确定"))
                        .font(.headline)
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(
                            GlassStyle.qqBlue.opacity(remainingSeconds > 0 ? 0.4 : 1),
                            in: RoundedRectangle(cornerRadius: 16)
                        )
                }
                .buttonStyle(.plain)
                .disabled(remainingSeconds > 0)
                .accessibilityIdentifier("startupNoticeConfirm")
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
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("startupNotice")
        }
        .task {
            await countDown()
        }
    }

    @MainActor
    private func countDown() async {
        // 使用单调时钟和固定截止时间，避免系统时间调整与调度延迟影响十秒限制。
        let clock = ContinuousClock()
        let startedAt = clock.now
        for elapsedSeconds in 1...10 {
            do {
                try await clock.sleep(until: startedAt.advanced(by: .seconds(elapsedSeconds)))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            remainingSeconds = 10 - elapsedSeconds
        }
    }
}
