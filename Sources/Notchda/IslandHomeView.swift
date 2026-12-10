import AppKit
import Combine
import SwiftUI

struct WeatherHeaderPillView: View {
    @ObservedObject var weather: WeatherService
    let onOpen: () -> Void

    var body: some View {
        let snapshot = weather.snapshot
        Button(action: onOpen) {
            HStack(spacing: 5) {
                Image(systemName: snapshot.conditionSymbol)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(snapshot.conditionTint)

                Text(snapshot.isAvailable ? "\(snapshot.temperature)°" : "--°")
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.white)

                if snapshot.isAvailable {
                    Text(snapshot.conditionText)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.86))
                        .lineLimit(1)

                    if !snapshot.locationName.isEmpty {
                        Text("· \(snapshot.locationName)")
                            .font(.system(size: 9.8, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.58))
                            .lineLimit(1)
                    }

                    Text("↑\(snapshot.highTemperature)° ↓\(snapshot.lowTemperature)°")
                        .font(.system(size: 9.5, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color.white.opacity(0.48))
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(
                Capsule()
                    .fill(Color.white.opacity(0.06))
                    .overlay(
                        Capsule().stroke(Color.white.opacity(0.09), lineWidth: 0.6)
                    )
            )
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
        .help("날씨 앱 열기")
        .accessibilityLabel(snapshot.isAvailable
            ? "\(snapshot.locationName) 날씨 \(snapshot.temperature)도 \(snapshot.conditionText)"
            : "날씨 정보 없음")
    }
}

struct CalendarSpotlightView: View {
    @ObservedObject var calendar: CalendarService
    let onOpen: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // 1. Header with week range & prev / today / next navigation (full width inside card)
            HStack(spacing: 4) {
                Button(action: onOpen) {
                    HStack(spacing: 4) {
                        Image(systemName: "calendar")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color(red: 1.0, green: 0.36, blue: 0.36))
                        Text(calendar.weekHeaderTitle)
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.white.opacity(0.94))
                            .lineLimit(1)
                    }
                }
                .buttonStyle(.plain)
                .help("캘린더 앱 열기")

                Spacer(minLength: 4)

                HStack(spacing: 3) {
                    Button {
                        calendar.moveWeek(by: -1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(Color.white.opacity(0.78))
                            .frame(width: 18, height: 17)
                            .background(Capsule().fill(Color.white.opacity(0.09)))
                    }
                    .buttonStyle(.plain)
                    .help("이전 주")

                    Button {
                        calendar.jumpToToday()
                    } label: {
                        Text("오늘")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(
                                calendar.isCurrentWeekDisplayed
                                    ? Color.white.opacity(0.75)
                                    : Color.black
                            )
                            .padding(.horizontal, 6)
                            .frame(height: 17)
                            .background(
                                Capsule().fill(
                                    calendar.isCurrentWeekDisplayed
                                        ? Color.white.opacity(0.09)
                                        : Color.white.opacity(0.92)
                                )
                            )
                    }
                    .buttonStyle(.plain)
                    .help("오늘로 이동")

                    Button {
                        calendar.moveWeek(by: 1)
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(Color.white.opacity(0.78))
                            .frame(width: 18, height: 17)
                            .background(Capsule().fill(Color.white.opacity(0.09)))
                    }
                    .buttonStyle(.plain)
                    .help("다음 주")
                }
            }
            .frame(height: 18)

            // 2. 7-day horizontal weekly strip (always visible even if Calendar permission is denied)
            HStack(spacing: 3) {
                ForEach(calendar.weekDays) { day in
                    Button {
                        withAnimation(.easeOut(duration: 0.14)) {
                            calendar.selectDate(day.date)
                        }
                    } label: {
                        VStack(spacing: 1.5) {
                            Text(day.weekdaySymbol)
                                .font(.system(size: 8.5, weight: day.isToday || day.isSelected ? .bold : .medium))
                                .foregroundStyle(weekdayColor(for: day))

                            Text("\(day.dayNumber)")
                                .font(.system(size: 10.5, weight: day.isSelected || day.isToday ? .bold : .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(dayNumberColor(for: day))

                            Circle()
                                .fill(eventDotColor(for: day))
                                .frame(width: 3.8, height: 3.8)
                                .opacity(day.hasEvents ? 1.0 : 0.0)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(dayBackgroundColor(for: day))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(dayBorderColor(for: day), lineWidth: 0.7)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(height: 38)

            // 3. Selected date events or permission prompt
            if calendar.authorizationDenied {
                Button(action: onOpen) {
                    HStack(spacing: 6) {
                        Image(systemName: "lock.circle")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.white.opacity(0.58))
                        Text("캘린더 권한 필요 · 설정 열기")
                            .font(.system(size: 9.8, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.80))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                            .fill(Color.white.opacity(0.05))
                    )
                }
                .buttonStyle(.plain)
            } else if calendar.selectedDateEvents.isEmpty {
                Button(action: onOpen) {
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark.circle")
                            .font(.system(size: 10))
                            .foregroundStyle(Color.white.opacity(0.42))
                        Text("선택한 날짜에 예정된 일정 없음")
                            .font(.system(size: 9.8, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.65))
                            .lineLimit(1)
                        Spacer(minLength: 2)
                    }
                    .padding(.horizontal, 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                            .fill(Color.white.opacity(0.04))
                    )
                }
                .buttonStyle(.plain)
            } else {
                let dayEvents = calendar.selectedDateEvents
                ScrollView(.vertical, showsIndicators: dayEvents.count >= 3) {
                    VStack(alignment: .leading, spacing: 2.5) {
                        ForEach(dayEvents) { event in
                            eventRowView(event: event, totalCount: dayEvents.count)
                        }
                    }
                    .padding(.trailing, dayEvents.count >= 3 ? 4 : 0)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6.5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: IslandDesignTokens.cardCornerRadius, style: .continuous)
                .fill(Color.white.opacity(IslandDesignTokens.cardFillOpacity))
                .overlay(
                    RoundedRectangle(cornerRadius: IslandDesignTokens.cardCornerRadius, style: .continuous)
                        .stroke(Color.white.opacity(IslandDesignTokens.cardStrokeOpacity), lineWidth: 0.6)
                )
        )
    }

    private func eventRowView(event: CalendarEventItem, totalCount: Int) -> some View {
        let rowHeight: CGFloat = {
            if totalCount == 1 { return 42 }
            if totalCount == 2 { return 23 }
            return 19.5
        }()
        return Button(action: onOpen) {
            HStack(spacing: 5) {
                Capsule()
                    .fill(Color(nsColor: event.calendarColor))
                    .frame(width: 2.8, height: 12)

                if event.isAllDay {
                    Text("종일")
                        .font(.system(size: 8.2, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.88))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 0.5)
                        .background(Capsule().fill(Color.white.opacity(0.14)))
                }

                Text(event.title)
                    .font(.system(size: 9.8, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.94))
                    .lineLimit(1)

                Spacer(minLength: 3)

                Text(calendar.formattedTimeRange(for: event, on: calendar.selectedDate))
                    .font(.system(size: 8.8, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color.white.opacity(0.58))
                    .lineLimit(1)
            }
            .padding(.horizontal, 6.5)
            .frame(height: rowHeight)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                    .fill(Color.white.opacity(0.05))
            )
        }
        .buttonStyle(.plain)
    }

    private func weekdayColor(for day: CalendarWeekDay) -> Color {
        if day.isSelected && day.isToday {
            return Color.white.opacity(0.96)
        }
        if day.isSelected {
            return Color.white.opacity(0.94)
        }
        if day.isToday {
            return Color(red: 1.0, green: 0.44, blue: 0.44)
        }
        return Color.white.opacity(0.50)
    }

    private func dayNumberColor(for day: CalendarWeekDay) -> Color {
        if day.isSelected {
            return Color.white
        }
        if day.isToday {
            return Color(red: 1.0, green: 0.44, blue: 0.44)
        }
        return Color.white.opacity(0.86)
    }

    private func dayBackgroundColor(for day: CalendarWeekDay) -> Color {
        if day.isSelected && day.isToday {
            return Color(red: 0.92, green: 0.26, blue: 0.26).opacity(0.85)
        }
        if day.isSelected {
            return Color.white.opacity(0.20)
        }
        if day.isToday {
            return Color(red: 1.0, green: 0.32, blue: 0.32).opacity(0.12)
        }
        return Color.white.opacity(0.04)
    }

    private func dayBorderColor(for day: CalendarWeekDay) -> Color {
        if day.isSelected {
            return Color.white.opacity(0.35)
        }
        if day.isToday {
            return Color(red: 1.0, green: 0.38, blue: 0.38).opacity(0.52)
        }
        return Color.white.opacity(0.06)
    }

    private func eventDotColor(for day: CalendarWeekDay) -> Color {
        if day.isSelected && day.isToday {
            return Color.white
        }
        if let firstColor = day.eventColors.first {
            return Color(nsColor: firstColor)
        }
        return Color(red: 0.45, green: 0.84, blue: 1.0)
    }
}

struct HomeTabCardView: View {
    @ObservedObject var model: AppState
    let contentRevealProgress: CGFloat

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 8) {
                CalendarSpotlightView(
                    calendar: model.calendar,
                    onOpen: model.openCalendarApp
                )
                .frame(height: 126)

                HomeTimerBarView(timer: model.timer)
                    .frame(height: 104)
            }
            .frame(maxWidth: .infinity)

            HomeQuickSettingsView(
                hardware: model.hardware,
                settings: model.settings,
                onInteractionChanged: model.setHardwareInteractionActive
            )
            .frame(width: 142, height: 238)
        }
        .padding(.horizontal, IslandDesignTokens.horizontalInset)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct HomeTimerBarView: View {
    @ObservedObject var timer: TimerService
    @FocusState private var isTimeFieldFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            // 1. 88x88pt Interactive Circular Timer Dial with center mm:ss readout & inline TextField
            CircularTimerDialView(
                timer: timer,
                tint: statusColor,
                isTimeFieldFocused: $isTimeFieldFocused,
                onCenterTap: {
                    timer.beginTimeTextEditing()
                    isTimeFieldFocused = true
                }
            )
            .frame(
                width: IslandDesignTokens.circularDialSize,
                height: IslandDesignTokens.circularDialSize
            )

            // 2. Right-side compact controls (Presets / Step / Start / Inline Edit Commit)
            VStack(alignment: .leading, spacing: 5) {
                if timer.isEditingTimeText {
                    inlineTimeEditorControls
                } else {
                    standardTimerSideControls
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(timerBarBackground)
        .onDisappear {
            // A lingering edit or drag would keep blocking auto-collapse.
            if timer.isDraggingDial { timer.endDialInteraction(commit: false) }
            if timer.isEditingTimeText { timer.cancelTimeTextEditing() }
        }
    }

    private var timerBarBackground: some View {
        let borderColor: Color = timer.isInFinalTenSeconds
            ? Color(red: 1.0, green: 0.62, blue: 0.22).opacity(0.48)
            : Color.white.opacity(IslandDesignTokens.cardStrokeOpacity)
        return RoundedRectangle(cornerRadius: IslandDesignTokens.cardCornerRadius, style: .continuous)
            .fill(Color.white.opacity(IslandDesignTokens.cardFillOpacity))
            .overlay(
                RoundedRectangle(cornerRadius: IslandDesignTokens.cardCornerRadius, style: .continuous)
                    .stroke(borderColor, lineWidth: 0.6)
            )
    }

    private var inlineTimeEditorControls: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("시간 직접 입력")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.75))

            Button {
                if timer.commitTimeTextEditing() {
                    isTimeFieldFocused = false
                }
            } label: {
                Text("적용")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: 24)
                    .background(Capsule().fill(Color.white.opacity(0.94)))
            }
            .buttonStyle(.plain)

            Button {
                timer.cancelTimeTextEditing()
                isTimeFieldFocused = false
            } label: {
                Text("취소")
                    .font(.system(size: 9.8, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.82))
                    .frame(maxWidth: .infinity)
                    .frame(height: 22)
                    .background(Capsule().fill(Color.white.opacity(0.11)))
            }
            .buttonStyle(.plain)

            if let error = timer.timeInputError {
                Text(error)
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundStyle(Color.orange)
                    .lineLimit(2)
            }
        }
        .onAppear {
            isTimeFieldFocused = true
        }
    }

    @ViewBuilder
    private var standardTimerSideControls: some View {
        switch timer.phase {
        case .idle:
            // Primary Start + +/- step row
            HStack(spacing: 4) {
                Button {
                    timer.start()
                } label: {
                    Text("시작")
                        .font(.system(size: 10.2, weight: .semibold))
                        .foregroundStyle(Color.black)
                        .frame(maxWidth: .infinity)
                        .frame(height: 24)
                        .background(Capsule().fill(Color.white.opacity(0.94)))
                }
                .buttonStyle(.plain)

                stepAdjustPair
            }

            // 2x2 Preset grid
            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    presetChipButton(for: .oneMin)
                    presetChipButton(for: .fiveMin)
                }
                HStack(spacing: 4) {
                    presetChipButton(for: .tenMin)
                    presetChipButton(for: .twentyFiveMin)
                }
            }

        case .running:
            timerActionButton("일시정지", prominent: true) {
                timer.pause()
            }
            HStack(spacing: 4) {
                timerActionButton("재시작", prominent: false) {
                    timer.restart()
                }
                timerActionButton("취소", prominent: false) {
                    timer.cancel()
                }
            }
            HStack(spacing: 4) {
                Text("1분 조절")
                    .font(.system(size: 8.8, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.52))
                Spacer(minLength: 0)
                stepAdjustPair
            }

        case .paused:
            timerActionButton("재개", prominent: true) {
                timer.resume()
            }
            HStack(spacing: 4) {
                timerActionButton("재시작", prominent: false) {
                    timer.restart()
                }
                timerActionButton("취소", prominent: false) {
                    timer.cancel()
                }
            }
            HStack(spacing: 4) {
                Text("일시정지됨")
                    .font(.system(size: 8.8, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.52))
                Spacer(minLength: 0)
                stepAdjustPair
            }

        case .completed:
            timerActionButton("확인", prominent: true) {
                timer.dismissCompleted()
            }
            timerActionButton("다시 시작", prominent: false) {
                timer.restart()
            }
        }
    }

    private var stepAdjustPair: some View {
        HStack(spacing: 2) {
            Button {
                timer.stepDuration(by: -1)
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.82))
                    .frame(width: 18, height: 22)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.white.opacity(0.10))
                    )
            }
            .buttonStyle(.plain)
            .help("시간 감소")

            Button {
                timer.stepDuration(by: 1)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.82))
                    .frame(width: 18, height: 22)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.white.opacity(0.10))
                    )
            }
            .buttonStyle(.plain)
            .help("시간 증가")
        }
    }

    private func presetChipButton(for preset: TimerService.Preset) -> some View {
        let isCurrentPreset = abs(timer.configuredDuration - preset.seconds) < 0.5
        let weight: Font.Weight = isCurrentPreset ? .semibold : .medium
        let textColor: Color = isCurrentPreset ? Color.white : Color.white.opacity(0.78)
        let fillOpacity: Double = isCurrentPreset ? 0.18 : 0.08
        return Button {
            timer.applyConfiguredDuration(preset.seconds, startIfIdle: true)
        } label: {
            Text(preset.title)
                .font(.system(size: 9.5, weight: weight, design: .rounded))
                .foregroundStyle(textColor)
                .frame(maxWidth: .infinity)
                .frame(height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        .fill(Color.white.opacity(fillOpacity))
                )
        }
        .buttonStyle(.plain)
    }

    private var statusColor: Color {
        if timer.phase == .completed {
            return Color(red: 1.0, green: 0.45, blue: 0.28)
        }
        if timer.isInFinalTenSeconds {
            return Color(red: 1.0, green: 0.62, blue: 0.22)
        }
        if timer.phase == .paused {
            return Color.white.opacity(0.65)
        }
        return Color(red: 0.45, green: 0.84, blue: 1.0)
    }

    private func timerActionButton(
        _ title: String,
        prominent: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 9.8, weight: .semibold))
                .foregroundStyle(prominent ? Color.black : Color.white.opacity(0.88))
                .frame(maxWidth: .infinity)
                .frame(height: prominent ? 24 : 22)
                .background(
                    Capsule().fill(prominent ? Color.white.opacity(0.94) : Color.white.opacity(0.11))
                )
        }
        .buttonStyle(.plain)
    }
}

/// Interactive 88x88pt 60-minute circular timer dial with continuous signed-angle delta tracking
/// (no 0°/360° wrap-around jump) and center `mm:ss` countdown / inline `TextField` editing.
struct CircularTimerDialView: View {
    @ObservedObject var timer: TimerService
    let tint: Color
    var isTimeFieldFocused: FocusState<Bool>.Binding
    let onCenterTap: () -> Void

    var body: some View {
        GeometryReader { proxy in
            let size = min(proxy.size.width, proxy.size.height)
            let center = CGPoint(x: size / 2, y: size / 2)
            let radius = (size - 10) / 2
            let fraction = timer.dialNormalizedFraction
            let angleRadians = (-Double.pi / 2.0) + (2.0 * Double.pi * fraction)
            let thumbX = center.x + radius * CGFloat(cos(angleRadians))
            let thumbY = center.y + radius * CGFloat(sin(angleRadians))

            ZStack {
                // 12 5-minute tick marks around the inner bezel
                ForEach(0..<12, id: \.self) { index in
                    let tickAngle = Double(index) * (Double.pi / 6.0)
                    let isMajor = index % 3 == 0
                    let innerR = radius - (isMajor ? 6.5 : 5.0)
                    let outerR = radius - 2.5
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
                    .stroke(Color.white.opacity(isMajor ? 0.34 : 0.16), lineWidth: isMajor ? 1.1 : 0.8)
                }

                // Track ring
                Circle()
                    .stroke(Color.white.opacity(0.13), lineWidth: 4.5)
                    .frame(width: radius * 2, height: radius * 2)

                // Active clockwise arc (0...60 min = 0...1 turn)
                Circle()
                    .trim(from: 0, to: max(0.015, CGFloat(fraction)))
                    .stroke(
                        tint,
                        style: StrokeStyle(lineWidth: 4.5, lineCap: .round)
                    )
                    .frame(width: radius * 2, height: radius * 2)
                    .rotationEffect(.degrees(-90))

                // Draggable thumb on circumference
                Circle()
                    .fill(Color.white)
                    .frame(width: timer.isDraggingDial ? 10 : 8.5, height: timer.isDraggingDial ? 10 : 8.5)
                    .shadow(color: tint.opacity(0.75), radius: 3.5)
                    .position(x: thumbX, y: thumbY)

                // Center mm:ss readout or inline TextField inside the ring
                if timer.isEditingTimeText {
                    VStack(spacing: 1) {
                        TextField("05:00", text: $timer.timeInputText)
                            .textFieldStyle(.plain)
                            .multilineTextAlignment(.center)
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Color.white)
                            .frame(width: 54)
                            .padding(.vertical, 2)
                            .background(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(Color.white.opacity(0.14))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                                            .strokeBorder(tint.opacity(0.85), lineWidth: 1.0)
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

                        Text("mm:ss")
                            .font(.system(size: 7.8, weight: .medium, design: .rounded))
                            .foregroundStyle(tint.opacity(0.90))
                    }
                } else {
                    Button(action: onCenterTap) {
                        VStack(spacing: 1) {
                            Text(timer.phase == .completed ? "완료" : timer.formattedDialReadout)
                                .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(timer.isDraggingDial ? tint : Color.white.opacity(0.96))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)

                            Text(centerSubtitle)
                                .font(.system(size: 8.2, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.48))
                                .lineLimit(1)
                        }
                        .frame(width: radius * 1.45, height: radius * 1.45)
                        .background(
                            Circle()
                                .fill(Color.white.opacity(timer.isDraggingDial ? 0.08 : 0.035))
                        )
                    }
                    .buttonStyle(.plain)
                    .help("클릭하여 시간(mm:ss) 직접 입력 · 원형 테두리를 드래그해 시간 조절")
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
                        // Ignore clicks near the center button so center tap opens inline mm:ss editing cleanly
                        guard hypot(dx, dy) >= Double(radius * 0.55) else { return }
                        let angle = atan2(dy, dx)
                        if !timer.isDraggingDial {
                            timer.beginDialInteraction(atAngleRadians: angle)
                        } else {
                            timer.updateDialInteraction(toAngleRadians: angle)
                        }
                    }
                    .onEnded { _ in
                        if timer.isDraggingDial {
                            timer.endDialInteraction(commit: true)
                        }
                    }
            )
            // Time changes require an intentional ring drag or explicit input.
            // A trackpad gesture over the dial must not silently rewrite its duration.
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("원형 타이머 다이얼 \(timer.formattedDialReadout)")
    }

    private var centerSubtitle: String {
        if timer.isDraggingDial {
            return "다이얼 조절"
        }
        switch timer.phase {
        case .idle:
            return "탭해 입력"
        case .running:
            return "진행 중"
        case .paused:
            return "일시정지"
        case .completed:
            return "종료됨"
        }
    }
}

struct HomeQuickSettingsView: View {
    @ObservedObject var hardware: HardwareControlService
    @ObservedObject var settings: AppSettings
    let onInteractionChanged: (Bool) -> Void

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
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
            .frame(height: 164)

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
            .frame(height: 66)
        }
    }
}
