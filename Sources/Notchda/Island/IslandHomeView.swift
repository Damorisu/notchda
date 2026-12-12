import AppKit
import SwiftUI

struct CalendarSpotlightView: View {
    @Environment(\.islandContrast) private var contrast
    @Environment(\.islandSystemReduceMotion) private var systemReduceMotion
    @Environment(\.islandReduceMotion) private var reduceMotion
    let calendar: CalendarService
    let onOpen: () -> Void

    private static let eventRowHeight: CGFloat = 28
    private static let visibleEventRows: CGFloat = 2
    private static let todayRed = Color(red: 0.90, green: 0.28, blue: 0.26)

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            weekStrip
            events
                .frame(
                    height: Self.eventRowHeight * Self.visibleEventRows + 4,
                    alignment: .top
                )
        }
        .padding(6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .islandCard(topOpacity: 0.48, bottomOpacity: 0.36)
    }

    private var header: some View {
        HStack(spacing: 4) {
            Button(action: onOpen) {
                Text(calendar.weekHeaderTitle)
                    .font(.system(size: IslandDesignTokens.labelSize, weight: .semibold))
                    .foregroundStyle(IslandDesignTokens.primaryText)
                    .lineLimit(1)
            }
            .buttonStyle(IslandInteractionButtonStyle())
            .help("캘린더 열기")

            Spacer(minLength: 4)

            navButton(symbol: "chevron.left", help: "이전 주") { calendar.moveWeek(by: -1) }

            Button {
                calendar.jumpToToday()
            } label: {
                Text("오늘")
                    .font(.system(size: IslandDesignTokens.captionSize, weight: .semibold))
                    .foregroundStyle(
                        calendar.isCurrentWeekDisplayed ? Color.white.opacity(contrast == .increased ? 0.88 : 0.78) : Color.black
                    )
                    .padding(.horizontal, 7)
                    .frame(height: 28)
                    .islandControlSurface(Capsule(), role: calendar.isCurrentWeekDisplayed ? .standard : .prominent)
            }
            .buttonStyle(IslandInteractionButtonStyle())
            .help("오늘로 이동")

            navButton(symbol: "chevron.right", help: "다음 주") { calendar.moveWeek(by: 1) }
        }
        .frame(height: 28)
    }

    private func navButton(symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: IslandDesignTokens.captionSize - 1, weight: .bold))
                .foregroundStyle(IslandTextStyle.secondary)
                .frame(width: 28, height: 28)
                .islandControlSurface(Circle(), role: .standard)
        }
        .buttonStyle(IslandInteractionButtonStyle(shape: Circle()))
        .help(help)
        .accessibilityLabel(help)
    }

    /// Always visible, even when Calendar access is denied.
    private var weekStrip: some View {
        HStack(spacing: 2) {
            ForEach(calendar.weekDays) { day in
                Button {
                    withAnimation(systemReduceMotion || reduceMotion ? nil : IslandDesignTokens.spring) {
                        calendar.selectDate(day.date)
                    }
                } label: {
                    VStack(spacing: 1) {
                        Text(day.weekdaySymbol)
                            .font(.system(size: IslandDesignTokens.captionSize, weight: .medium))
                            .foregroundStyle(
                                day.isSelected ? Color.white.opacity(contrast == .increased ? 0.88 : 0.78) : Color.white.opacity(contrast == .increased ? 0.80 : 0.66)
                            )

                        Text("\(day.dayNumber)")
                            .font(.system(size: IslandDesignTokens.bodySize, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(dayNumberColor(for: day))

                        Circle()
                            .fill(day.isToday ? Self.todayRed : eventDotColor(for: day))
                            .frame(width: 3.5, height: 3.5)
                            .opacity(day.hasEvents || day.isToday ? 1 : 0)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background {
                        if day.isSelected {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.black.opacity(0.42))
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.34), lineWidth: 1))
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(IslandInteractionButtonStyle(shape: RoundedRectangle(cornerRadius: 8, style: .continuous)))
                .qaControl("calendar-\(day.dayNumber)")
                .accessibilityLabel(day.date.formatted(date: .complete, time: .omitted))
                .accessibilityAddTraits(day.isSelected ? .isSelected : [])
            }
        }
    }

    @ViewBuilder
    private var events: some View {
        if calendar.authorizationDenied {
            messageRow(symbol: "lock", text: "캘린더 권한 필요")
        } else if calendar.selectedDateEvents.isEmpty {
            messageRow(symbol: "checkmark", text: "일정 없음")
        } else {
            let dayEvents = calendar.selectedDateEvents
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(dayEvents) { event in
                        eventRow(event)
                    }
                }
            }
        }
    }

    private func messageRow(symbol: String, text: String) -> some View {
        Button(action: onOpen) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: IslandDesignTokens.captionSize, weight: .semibold))
                Text(text)
                    .font(.system(size: IslandDesignTokens.labelSize, weight: .medium))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(IslandTextStyle.tertiary)
            .padding(.horizontal, 8)
            .frame(height: Self.eventRowHeight)
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(IslandInteractionButtonStyle(shape: RoundedRectangle(cornerRadius: 8, style: .continuous)))
    }

    private func eventRow(_ event: CalendarEventItem) -> some View {
        Button(action: onOpen) {
            HStack(spacing: 6) {
                Capsule()
                    .fill(Color(nsColor: event.calendarColor))
                    .frame(width: 3, height: 11)

                Text(event.title)
                    .font(.system(size: IslandDesignTokens.labelSize, weight: .medium))
                    .foregroundStyle(IslandDesignTokens.primaryText)
                    .lineLimit(1)

                Spacer(minLength: 4)

                Text(calendar.formattedTimeRange(for: event, on: calendar.selectedDate))
                    .font(.system(size: IslandDesignTokens.captionSize, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(IslandTextStyle.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 7)
            .frame(height: Self.eventRowHeight)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.black.opacity(0.22))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.white.opacity(0.06)))
            )
        }
        .buttonStyle(IslandInteractionButtonStyle(shape: RoundedRectangle(cornerRadius: 8, style: .continuous)))
    }

    private func dayNumberColor(for day: CalendarWeekDay) -> Color {
        if day.isToday { return IslandDesignTokens.primaryText }
        return day.isSelected ? IslandDesignTokens.primaryText : Color.white.opacity(contrast == .increased ? 0.88 : 0.78)
    }

    private func eventDotColor(for day: CalendarWeekDay) -> Color {
        if let firstColor = day.eventColors.first {
            return Color(nsColor: firstColor)
        }
        return Color.white.opacity(contrast == .increased ? 0.88 : 0.78)
    }
}

struct HomeTabCardView: View {
    @Environment(\.islandContrast) private var contrast
    let model: AppState

    private static let timerRowHeight: CGFloat = 80
    private static let quickSettingsWidth: CGFloat = 128

    var body: some View {
        HStack(alignment: .top, spacing: IslandDesignTokens.spacing) {
            VStack(spacing: IslandDesignTokens.spacing) {
                CalendarSpotlightView(
                    calendar: model.calendar,
                    onOpen: model.openCalendarApp
                )

                HomeTimerBarView(timer: model.timer)
                    .frame(height: Self.timerRowHeight)
            }
            .frame(maxWidth: .infinity)

            HomeQuickSettingsView(
                hardware: model.hardware,
                settings: model.settings,
                onInteractionChanged: model.setHardwareInteractionActive
            )
            .frame(width: Self.quickSettingsWidth)
        }
        .padding(.horizontal, IslandDesignTokens.horizontalInset)
        .padding(.top, IslandDesignTokens.bodyTopInset)
        .padding(.bottom, IslandDesignTokens.contentInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct HomeTimerBarView: View {
    @Environment(\.auditImageRendering) private var auditImageRendering
    @Environment(\.islandContrast) private var contrast
    @Namespace private var timerMorph
    @Environment(\.islandSystemReduceMotion) private var systemReduceMotion
    @Environment(\.islandReduceMotion) private var reduceMotion
    let timer: TimerService
    @FocusState private var isTimeFieldFocused: Bool

    private static let dialSize: CGFloat = 64
    private static let buttonHeight: CGFloat = 28
    private static let presets: [TimerService.Preset] = [.fiveMin, .tenMin, .twentyFiveMin]

    var body: some View {
        HStack(spacing: 10) {
            CircularTimerDialView(
                timer: timer,
                tint: statusColor,
                isTimeFieldFocused: $isTimeFieldFocused,
                onCenterTap: {
                    timer.beginTimeTextEditing()
                    isTimeFieldFocused = true
                }
            )
            .frame(width: Self.dialSize, height: Self.dialSize)
            .qaControl("timer-dial")

            VStack(spacing: IslandDesignTokens.spacing) {
                if timer.isEditingTimeText {
                    editingControls
                } else {
                    standardControls
                }
            }
            .frame(maxWidth: .infinity)
            .islandControlGroup()
        }
        .animation(systemReduceMotion || reduceMotion ? nil : .spring(response: 0.24, dampingFraction: 0.84), value: timer.phase)
        .padding(6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .islandCard(
            fill: .black.opacity(0.36),
            stroke: timer.isInFinalTenSeconds
                ? IslandDesignTokens.urgentTint.opacity(0.48)
                : IslandDesignTokens.hairline
        )
        .background {
            if !auditImageRendering { TimerEditingKeyFocus(editing: timer.isEditingTimeText) }
        }
        .onDisappear {
            // A lingering edit or drag would keep blocking auto-collapse.
            if timer.isDraggingDial { timer.endDialInteraction(commit: false) }
            if timer.isEditingTimeText { timer.cancelTimeTextEditing() }
        }
    }

    @ViewBuilder
    private var editingControls: some View {
        HStack(spacing: 6) {
            capsuleButton("적용", prominent: true) {
                if timer.commitTimeTextEditing() {
                    isTimeFieldFocused = false
                }
            }
            capsuleButton("취소", prominent: false) {
                timer.cancelTimeTextEditing()
                isTimeFieldFocused = false
            }
        }
        Text(timer.timeInputError ?? "mm:ss 입력")
            .font(.system(size: IslandDesignTokens.captionSize, weight: .medium))
            .foregroundStyle(timer.timeInputError == nil ? Color.white.opacity(contrast == .increased ? 0.88 : 0.78) : Color.orange)
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .frame(height: Self.buttonHeight)
            .background(Capsule().fill(.black.opacity(0.38)))
            .onAppear { isTimeFieldFocused = true }
    }

    @ViewBuilder
    private var standardControls: some View {
        switch timer.phase {
        case .idle:
            HStack(spacing: 6) {
                capsuleButton("시작", prominent: true) { timer.start() }
                stepButtons
            }
            HStack(spacing: 6) {
                ForEach(Self.presets) { preset in
                    presetButton(preset)
                }
            }

        case .running, .paused:
            let isRunning = timer.phase == .running
            HStack(spacing: 6) {
                capsuleButton(isRunning ? "일시정지" : "재개", prominent: true) {
                    if isRunning { timer.pause() } else { timer.resume() }
                }
                capsuleButton("취소", prominent: false) { timer.cancel() }
            }
            HStack(spacing: 6) {
                capsuleButton("재시작", prominent: false) { timer.restart() }
                stepButtons
            }

        case .completed:
            capsuleButton("확인", prominent: true) { timer.dismissCompleted() }
            capsuleButton("다시 시작", prominent: false) { timer.restart() }
        }
    }

    private var stepButtons: some View {
        HStack(spacing: 6) {
            stepButton(symbol: "minus", help: "1분 줄이기") { timer.stepDuration(by: -1) }
            stepButton(symbol: "plus", help: "1분 늘리기") { timer.stepDuration(by: 1) }
        }
    }

    private func stepButton(symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: IslandDesignTokens.captionSize, weight: .bold))
                .foregroundStyle(IslandDesignTokens.primaryText)
                .frame(width: Self.buttonHeight, height: Self.buttonHeight)
                .islandControlSurface(Circle(), role: .standard)
                .contentShape(Circle())
        }
        .buttonStyle(IslandInteractionButtonStyle(shape: Circle()))
        .help(help)
        .qaControl(symbol == "minus" ? "timer-minus" : "timer-plus")
        .accessibilityLabel(help)
    }

    private func presetButton(_ preset: TimerService.Preset) -> some View {
        let isCurrent = abs(timer.configuredDuration - preset.seconds) < 0.5
        return Button {
            timer.applyConfiguredDuration(preset.seconds, startIfIdle: true)
        } label: {
            Text(preset.title)
                .font(.system(size: IslandDesignTokens.labelSize, weight: isCurrent ? .semibold : .medium))
                .monospacedDigit()
                .foregroundStyle(isCurrent ? IslandDesignTokens.primaryText : Color.white.opacity(contrast == .increased ? 0.88 : 0.78))
                .frame(maxWidth: .infinity)
                .frame(height: Self.buttonHeight)
                .islandControlSurface(RoundedRectangle(cornerRadius: 8, style: .continuous), role: isCurrent ? .selected : .standard)
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(IslandInteractionButtonStyle(shape: RoundedRectangle(cornerRadius: 8, style: .continuous)))
        .qaControl("timer-preset-\(Int(preset.seconds / 60))")
    }

    private func capsuleButton(
        _ title: String,
        prominent: Bool,
        action: @escaping () -> Void
    ) -> some View {
        IslandCapsuleButton(title: title, prominent: prominent, height: Self.buttonHeight, cornerRadius: 8, action: action)
            .matchedGeometryEffect(id: prominent ? "timer-primary" : title, in: timerMorph)
            .qaControl(title == "시작" ? "timer-start" : "timer-\(title)")
    }

    private var statusColor: Color {
        if timer.phase == .completed {
            return Color(red: 1.0, green: 0.45, blue: 0.28)
        }
        if timer.isInFinalTenSeconds {
            return IslandDesignTokens.urgentTint
        }
        if timer.phase == .running {
            return Color(red: 0.45, green: 0.84, blue: 1.0)
        }
        return IslandDesignTokens.primaryText
    }
}

/// Interactive 60-minute circular timer dial with continuous signed-angle delta tracking
/// (no 0°/360° wrap-around jump) and a center `mm:ss` readout / inline `TextField`.
struct CircularTimerDialView: View {
    @State private var isHovered = false
    @Environment(\.islandReduceMotion) private var reduceMotion
    @Environment(\.islandContrast) private var contrast
    @Environment(\.auditImageRendering) private var auditImageRendering
    @Bindable var timer: TimerService
    let tint: Color
    var isTimeFieldFocused: FocusState<Bool>.Binding
    let onCenterTap: () -> Void

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let center = CGPoint(x: size / 2, y: size / 2)
            let ringWidth: CGFloat = 4
            let thumbSize: CGFloat = timer.isDraggingDial ? 9 : 8
            let radius = (size - 9) / 2
            let fraction = timer.dialNormalizedFraction
            let angleRadians = (-Double.pi / 2.0) + (2.0 * Double.pi * fraction)
            let thumbX = center.x + radius * CGFloat(cos(angleRadians))
            let thumbY = center.y + radius * CGFloat(sin(angleRadians))

            ZStack {
                Circle().fill(.white.opacity(isHovered ? 0.08 : 0))
                    .overlay(Circle().strokeBorder(.white.opacity(isHovered ? 0.22 : 0), lineWidth: 0.75))
                    .frame(width: radius * 1.3, height: radius * 1.3)
                    .allowsHitTesting(false)
                // 12 five-minute ticks inside the ring
                ForEach(0..<12, id: \.self) { index in
                    let tickAngle = Double(index) * (Double.pi / 6.0)
                    let isMajor = index % 3 == 0
                    let innerR = radius - (isMajor ? 6 : 5)
                    let outerR = radius - 3
                    Path { path in
                        path.move(
                            to: CGPoint(
                                x: center.x + innerR * CGFloat(cos(tickAngle)),
                                y: center.y + innerR * CGFloat(sin(tickAngle))
                            )
                        )
                        path.addLine(
                            to: CGPoint(
                                x: center.x + outerR * CGFloat(cos(tickAngle)),
                                y: center.y + outerR * CGFloat(sin(tickAngle))
                            )
                        )
                    }
                    .stroke(
                        isMajor ? IslandDesignTokens.emphasizedBorder : IslandDesignTokens.subtleBorder,
                        lineWidth: isMajor ? 1 : 0.75
                    )
                }

                Circle().fill(.black.opacity(0.34)).frame(width: radius * 2, height: radius * 2)

                // Track ring
                Circle()
                    .stroke(IslandDesignTokens.controlFill, lineWidth: ringWidth)
                    .frame(width: radius * 2, height: radius * 2)

                // Active clockwise arc (0...60 min = 0...1 turn)
                Circle()
                    .trim(from: 0, to: max(0.015, CGFloat(fraction)))
                    .stroke(tint, style: StrokeStyle(lineWidth: ringWidth, lineCap: .round))
                    .frame(width: radius * 2, height: radius * 2)
                    .rotationEffect(.degrees(-90))

                // Draggable thumb on circumference
                Circle()
                    .fill(IslandDesignTokens.primaryText)
                    .frame(width: thumbSize, height: thumbSize)
                    .position(x: thumbX, y: thumbY)

                // Center mm:ss readout or inline TextField inside the ring
                if timer.isEditingTimeText {
                    TextField("05:00", text: $timer.timeInputText)
                        .textFieldStyle(.plain)
                        .multilineTextAlignment(.center)
                        .font(.system(size: IslandDesignTokens.bodySize, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(IslandDesignTokens.primaryText)
                        .frame(width: 38, height: 18)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(IslandDesignTokens.controlFill)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .strokeBorder(IslandDesignTokens.emphasizedBorder, lineWidth: 1)
                                )
                        )
                        .focused(isTimeFieldFocused)
                        .onSubmit {
                            if timer.commitTimeTextEditing() {
                                isTimeFieldFocused.wrappedValue = false
                            }
                        }
                        .onExitCommand {
                            timer.cancelTimeTextEditing()
                            isTimeFieldFocused.wrappedValue = false
                        }
                } else {
                    Text(timer.phase == .completed ? "완료" : timer.formattedDialReadout)
                        .font(.system(size: IslandDesignTokens.bodySize, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(timer.isDraggingDial ? tint : IslandDesignTokens.primaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(width: radius * 1.3, height: radius * 1.3)
                        .contentShape(Circle())
                        .onTapGesture(count: 2, perform: onCenterTap)
                        .help("드래그·스크롤로 조절 · 더블클릭해 시간 입력")
                }
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { gesture in
                        guard !timer.isEditingTimeText else { return }
                        let dx = Double(gesture.location.x - center.x)
                        let dy = Double(gesture.location.y - center.y)
                        // Keep ring dragging separate from center text editing
                        guard hypot(dx, dy) >= Double(radius * 0.55) else { return }
                        let angle = atan2(dy, dx)
                        if !timer.isDraggingDial {
                            timer.beginDialInteraction(atAngleRadians: angle)
                        } else {
                            let previous = Int(timer.effectiveDialSeconds / 300)
                            timer.updateDialInteraction(toAngleRadians: angle, stepMode: NSEvent.modifierFlags.contains(.shift) ? .fineFiveSeconds : .fastOneMinute)
                            if previous != Int(timer.effectiveDialSeconds / 300), !DiagnosticIsolation.isActive {
                                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                            }
                        }
                    }
                    .onEnded { _ in
                        if timer.isDraggingDial {
                            timer.endDialInteraction(commit: true)
                        }
                    }
            )
            .background {
                if !auditImageRendering { ScrollWheelStepView { timer.stepDuration(by: $0) } }
            }
            .islandCursor(.grab)
        }
        .accessibilityElement(children: .combine)
        .onHover { isHovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: isHovered)
        .modifier(IslandKeyboardFocus(shape: Circle(), interactions: .automatic))
        .onKeyPress(keys: [.upArrow, .rightArrow, .downArrow, .leftArrow]) { press in
            guard press.modifiers.isEmpty else { return .ignored }
            timer.stepDuration(by: press.key == .upArrow || press.key == .rightArrow ? 1 : -1)
            return .handled
        }
        .accessibilityLabel("원형 타이머 다이얼")
        .accessibilityValue(timer.formattedDialReadout)
        .accessibilityAction(named: "시간 입력", onCenterTap)
        .onKeyPress(.return) { onCenterTap(); return .handled }
        .accessibilityAdjustableAction { timer.stepDuration(by: $0 == .increment ? 1 : -1) }
    }
}

struct HomeQuickSettingsView: View {
    @Environment(\.islandContrast) private var contrast
    let hardware: HardwareControlService
    let settings: AppSettings
    let onInteractionChanged: (Bool) -> Void

    private static let keyboardBarHeight: CGFloat = 2 * (IslandDesignTokens.shellBottomRadius - IslandDesignTokens.contentInset)

    var body: some View {
        VStack(spacing: IslandDesignTokens.spacing) {
            HStack(spacing: IslandDesignTokens.spacing) {
                ControlCenterSlider(
                    title: "음량",
                    symbol: hardware.audioOutput.speakerSymbol,
                    state: hardware.audioOutput,
                    reduceMotion: settings.reduceMotion,
                    onChange: hardware.setAudioVolume,
                    onStep: hardware.stepAudioVolume,
                    onOpenSettings: hardware.openSoundSettings,
                    onToggleMute: hardware.toggleAudioMute,
                    onInteractionChanged: onInteractionChanged
                )

                ControlCenterSlider(
                    title: "화면 밝기",
                    symbol: "sun.max.fill",
                    state: hardware.displayBrightness,
                    reduceMotion: settings.reduceMotion,
                    onChange: hardware.setDisplayBrightness,
                    onStep: hardware.stepDisplayBrightness,
                    onOpenSettings: hardware.openDisplaySettings,
                    onInteractionChanged: onInteractionChanged
                )
            }
            .frame(maxHeight: .infinity)

            // A capsule this tall is concentric with the shell's bottom corner.
            ControlCenterSlider(
                title: "키보드 밝기",
                symbol: "light.max",
                state: hardware.keyboardBacklight,
                axis: .horizontal,
                reduceMotion: settings.reduceMotion,
                onChange: hardware.setKeyboardBacklight,
                onStep: hardware.stepKeyboardBrightness,
                onOpenSettings: hardware.openKeyboardSettings,
                onInteractionChanged: onInteractionChanged
            )
            .frame(height: Self.keyboardBarHeight)
        }
    }
}

private struct TimerEditingKeyFocus: NSViewRepresentable {
    let editing: Bool
    final class Coordinator { var editing = false }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> NSView { PassiveView() }
    final class PassiveView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    func updateNSView(_ view: NSView, context: Context) {
        guard let window = view.window, context.coordinator.editing != editing else { return }
        context.coordinator.editing = editing
        if editing, !window.isKeyWindow { window.makeKey() }
        else if !editing, window.isKeyWindow { window.resignKey() }
    }
}
