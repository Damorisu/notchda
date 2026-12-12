import ServiceManagement
import Observation
import SwiftUI

@Observable
final class LaunchAtLoginController {
    private(set) var isEnabled = false
    private(set) var errorMessage: String?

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
    private let model: AppState

    init(model: AppState) {
        self.model = model
        super.init(window: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func ensureWindowLoaded() {
        guard window == nil else { return }
        let root = SettingsView(
            model: model,
            settings: model.settings,
            launchAtLogin: LaunchAtLoginController()
        )
        let newWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 560),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        newWindow.title = "Notchda 설정"
        newWindow.isReleasedWhenClosed = false
        newWindow.center()
        newWindow.contentView = NSHostingView(rootView: root)
        newWindow.titlebarAppearsTransparent = true
        window = newWindow
    }

    func present() {
        ensureWindowLoaded()
        NSApp.activate()
        window?.center()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }
}

private struct SettingsView: View {
    let model: AppState
    @Bindable var settings: AppSettings
    let launchAtLogin: LaunchAtLoginController

    private let commonMediaSources: [(key: String, label: String)] = [
        ("com.apple.Music", "Apple Music"),
        ("com.spotify.client", "Spotify"),
        ("com.google.Chrome", "Google Chrome"),
        ("com.apple.Safari", "Safari"),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                headerRow

                settingsGroup("표시 및 모션") {
                    Picker("아일랜드 위치", selection: $settings.screenPolicy) {
                        ForEach(ScreenPolicy.allCases) { policy in
                            Text(policy.title).tag(policy)
                        }
                    }
                    .pickerStyle(.menu)

                    HStack {
                        Text("자동 접기 지연")
                        Slider(value: $settings.autoCollapseDelay, in: 0.2...1.5, step: 0.05)
                        Text(settings.autoCollapseDelay, format: .number.precision(.fractionLength(2)))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 34)
                        Text("초").foregroundStyle(.secondary)
                    }

                    Picker("음향 그래프", selection: $settings.visualizationStyle) {
                        ForEach(AudioVisualizationStyle.allCases) { Text($0.title).tag($0) }
                    }
                    Toggle("실제 소리에 반응", isOn: $settings.reactsToAudio)
                    Text("오디오 캡처 권한을 사용합니다. 오디오는 저장하거나 전송하지 않습니다.")
                        .font(.caption).foregroundStyle(.secondary)
                    Toggle("움직임 줄이기", isOn: $settings.reduceMotion)
                    Toggle("타이머 완료 알림음", isOn: $settings.timerSoundEnabled)
                }

                settingsGroup("미디어 접힘 장식 (앨범·파형)") {
                    Text("비음악(영상·일반 YouTube·팟캐스트 등)은 펼친 화면에서 제어하고 접힌 양옆 장식은 기본 숨깁니다.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)

                    if let currentTrack = model.nowPlaying.track {
                        sourcePolicyRow(
                            key: currentTrack.sourcePolicyKey,
                            label: "현재 소스 (\(currentTrack.sourceName))"
                        )
                    }

                    ForEach(commonMediaSources, id: \.key) { item in
                        sourcePolicyRow(key: item.key, label: item.label)
                    }
                }

                settingsGroup("복사 기록 (클립보드)") {
                    Toggle(
                        "복사 기록 수집 활성화 (암호화 저장)",
                        isOn: Binding(
                            get: { settings.clipboardHistoryEnabled },
                            set: { model.clipboard.setEnabled($0) }
                        )
                    )

                    HStack {
                        Stepper(
                            "최대 보관 개수: \(settings.clipboardMaxItems)개",
                            value: $settings.clipboardMaxItems,
                            in: 20...500,
                            step: 20
                        )
                        Spacer()
                        Stepper(
                            "보관 기간: \(settings.clipboardRetentionDays)일",
                            value: $settings.clipboardRetentionDays,
                            in: 1...30,
                            step: 1
                        )
                    }

                    HStack {
                        Button("모든 복사 기록 삭제 (고정 포함)") {
                            model.clipboard.clearAll()
                        }
                        Spacer()
                        Button("직접 붙여넣기 권한 확인") {
                            _ = model.clipboard.requestAccessibilityPermissionPrompt()
                        }
                    }
                }

                settingsGroup("홈") {
                    HStack {
                        Toggle("날씨 표시", isOn: $settings.weatherEnabled)
                        Spacer()
                        Toggle("캘린더 일정 표시", isOn: $settings.calendarEnabled)
                    }

                    HStack {
                        Text("수동 도시 지정")
                        TextField("비워두면 현재 위치 (예: 서울)", text: $settings.weatherManualCity)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit {
                                model.weather.refreshNow(force: true)
                            }
                        Button("적용") {
                            model.weather.refreshNow(force: true)
                        }
                    }
                }

                settingsGroup("시스템") {
                    Toggle(
                        "로그인 시 자동 실행",
                        isOn: Binding(
                            get: { launchAtLogin.isEnabled },
                            set: { launchAtLogin.setEnabled($0) }
                        )
                    )
                    if let error = launchAtLogin.errorMessage {
                        Text(error)
                            .font(.system(size: 10))
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Text("macOS 14 이상 · 미디어·클립보드 데이터는 이 Mac 안에서만 처리되며 클립보드는 AES-GCM + Keychain으로 암호화됩니다.")
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .padding(22)
        }
        .frame(width: 520, height: 560)
    }

    private var headerRow: some View {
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
            .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text("Notchda")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                Text("Dynamic Island for Mac")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func sourcePolicyRow(key: String, label: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12))
            Spacer()
            Picker(
                "",
                selection: Binding(
                    get: { settings.ornamentPolicy(for: key) },
                    set: { newValue in
                        settings.setOrnamentPolicy(newValue, for: key)
                    }
                )
            ) {
                ForEach(MediaSourceOrnamentPolicy.allCases) { policy in
                    Text(policy.title).tag(policy)
                }
            }
            .labelsHidden()
            .frame(width: 140)
        }
    }

    private func settingsGroup<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 8, content: content)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 11).fill(.primary.opacity(0.045)))
        }
    }
}
