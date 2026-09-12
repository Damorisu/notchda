import ServiceManagement
import SwiftUI

final class LaunchAtLoginController: ObservableObject {
    @Published private(set) var isEnabled = false
    @Published private(set) var errorMessage: String?

    init() {
        refresh()
    }

    func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            errorMessage = nil
        } catch {
            errorMessage = "앱 번들로 실행할 때 설정할 수 있어요: \(error.localizedDescription)"
        }
        refresh()
    }

    private func refresh() {
        isEnabled = SMAppService.mainApp.status == .enabled
    }
}

final class SettingsWindowController: NSWindowController {
    init(model: AppState) {
        let root = SettingsView(
            settings: model.settings,
            launchAtLogin: LaunchAtLoginController()
        )
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 390),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Notchda 설정"
        window.isReleasedWhenClosed = false
        window.center()
        window.contentView = NSHostingView(rootView: root)
        window.titlebarAppearsTransparent = true
        super.init(window: window)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func present() {
        NSApp.activate(ignoringOtherApps: true)
        window?.center()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }
}

private struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var launchAtLogin: LaunchAtLoginController

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.black)
                        .overlay {
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(Color.white.opacity(0.18), lineWidth: 1)
                        }
                    Image(systemName: "capsule.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(.white)
                }
                .frame(width: 46, height: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Notchda")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                    Text("Dynamic Island for Mac")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            settingsGroup("동작") {
                Label("노치에 마우스를 올리면 부드럽게 열기", systemImage: "cursorarrow.rays")
                Toggle("움직임 줄이기", isOn: $settings.reduceMotion)
            }

            settingsGroup("표시") {
                Picker("아일랜드 위치", selection: $settings.screenPolicy) {
                    ForEach(ScreenPolicy.allCases) { policy in
                        Text(policy.title).tag(policy)
                    }
                }
                .pickerStyle(.menu)

                HStack {
                    Text("자동 접기")
                    Slider(value: $settings.autoCollapseDelay, in: 0.2...1.5, step: 0.05)
                    Text(settings.autoCollapseDelay, format: .number.precision(.fractionLength(2)))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 34)
                    Text("초").foregroundStyle(.secondary)
                }
            }

            settingsGroup("시스템") {
                Toggle(
                    "로그인 시 자동 실행",
                    isOn: Binding(
                        get: { launchAtLogin.isEnabled },
                        set: launchAtLogin.setEnabled
                    )
                )
                if let error = launchAtLogin.errorMessage {
                    Text(error)
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 0)

            Text("macOS 14 이상 · Now Playing 정보는 이 Mac 안에서만 처리")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .padding(24)
        .frame(width: 480, height: 390)
    }

    private func settingsGroup<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title.uppercased())
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 8, content: content)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 11).fill(.primary.opacity(0.045)))
        }
    }
}
