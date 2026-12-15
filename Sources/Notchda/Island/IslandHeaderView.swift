import SwiftUI

/// The expanded header lives in the ears beside the camera: one status on
/// the left, the tab capsule (or the volume HUD) on the right. The cutout
/// between them stays empty; `NotchGeometry.earRects` keeps both ears clear.
struct IslandHeaderView: View {
    let model: AppState

    var body: some View {
        let geometry = model.geometry
        GeometryReader { proxy in
            let ears = geometry.earRects(
                panelWidth: proxy.size.width,
                sideInset: IslandDesignTokens.horizontalInset
            )
            ZStack(alignment: .topLeading) {
                leadingEar
                    .frame(width: ears.left.width, height: ears.left.height, alignment: .leading)
                    .offset(x: ears.left.minX, y: ears.left.minY)

                trailingEar
                    .frame(width: ears.right.width, height: ears.right.height, alignment: .trailing)
                    .offset(x: ears.right.minX, y: ears.right.minY)
            }
        }
        .frame(height: geometry.headerHeight)
    }

    @ViewBuilder
    private var leadingEar: some View {
        Group {
            switch model.presentedTab {
            case .home:
                if model.settings.weatherEnabled {
                    WeatherEarStatus(weather: model.weather, onOpen: model.openWeatherApp)
                }
            case .media:
                if model.timer.isActive {
                    TimerEarStatus(timer: model.timer, preparation: model.preparation) {
                        withAnimation(IslandDesignTokens.spring) { model.activeTab = .home }
                    }
                }
            case .shelf:
                ShelfModeEarToggle(model: model)
            }
        }
        .id(model.presentedTab)
        .transition(.opacity)
    }

    private var trailingEar: some View {
        let showsHUD = model.isVolumeHUDVisible && model.presentedTab == .media
        return ZStack {
            if showsHUD {
                VolumeEarHUD(state: model.hardware.audioOutput)
                    .transition(.opacity)
            } else {
                IslandTabCapsule(model: model)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.16), value: showsHUD)
    }
}

/// Shared ear geometry so the tab capsule and the HUD swap in place.
enum EarMetrics {
    static let segmentWidth: CGFloat = 30
    static let padding: CGFloat = 2
    static let capsuleWidth = segmentWidth * CGFloat(IslandExpandedTab.allCases.count) + padding * 2
}

private struct EarCapsuleBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(width: EarMetrics.capsuleWidth, height: IslandDesignTokens.earControlHeight)
            .background(Capsule().fill(IslandDesignTokens.cardFill))
            .overlay(
                Capsule().strokeBorder(
                    IslandDesignTokens.hairline,
                    lineWidth: IslandDesignTokens.hairlineWidth
                )
            )
    }
}

struct IslandTabCapsule: View {
    let model: AppState
    @Environment(\.islandReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(IslandExpandedTab.allCases) { tab in
                let isSelected = model.presentedTab == tab
                Button {
                    guard model.activeTab != tab else { return }
                    withAnimation(reduceMotion ? IslandDesignTokens.reduceMotionAnimation : IslandDesignTokens.tabCapsuleSpring) { model.activeTab = tab }
                } label: {
                    Image(systemName: tab.symbolName)
                        .font(.system(size: IslandDesignTokens.labelSize, weight: .semibold))
                        .foregroundStyle(
                            isSelected ? IslandDesignTokens.primaryText : IslandDesignTokens.tertiaryText
                        )
                        .frame(
                            width: EarMetrics.segmentWidth,
                            height: IslandDesignTokens.earControlHeight - EarMetrics.padding * 2
                        )
                        .contentShape(Capsule())
                }
                .buttonStyle(IslandPressStyle(base: IslandInteractionButtonStyle(), preparation: model.preparation, destination: .tab(tab)))
                .qaControl("tab-" + (tab == .home ? "home" : tab == .media ? "media" : "shelf"))
                .help(tab.rawValue)
                .accessibilityLabel(tab.rawValue)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        // Keep the glass surface outside the icon container so it composites behind the buttons.
        .islandControlGroup(spacing: 0)
        .background {
            TabSelectionIndicator(tab: model.presentedTab)
                .allowsHitTesting(false)
        }
        .animation(reduceMotion ? IslandDesignTokens.reduceMotionAnimation : IslandDesignTokens.tabCapsuleSpring, value: model.presentedTab)
        .modifier(EarCapsuleBackground())
    }
}

/// Speaker symbol and level bar shown in place of the tabs while a scroll
/// changes the volume.
struct VolumeEarHUD: View {
    let state: HardwareSliderState

    var body: some View {
        let level = state.isMuted ? 0 : min(max(state.level, 0), 1)
        HStack(spacing: 7) {
            Image(systemName: state.speakerSymbol)
                .font(.system(size: IslandDesignTokens.labelSize, weight: .semibold))
                .foregroundStyle(IslandDesignTokens.primaryText)
                .frame(width: 16, alignment: .center)

            Capsule()
                .fill(IslandDesignTokens.inactiveTrack)
                .frame(height: 4)
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in
                        Capsule()
                            .fill(IslandDesignTokens.primaryText)
                            .frame(width: proxy.size.width * level)
                    }
                }
                .animation(.easeOut(duration: 0.12), value: level)
        }
        .padding(.horizontal, 9)
        .modifier(EarCapsuleBackground())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("음량")
        .accessibilityValue(state.isMuted ? "음소거" : state.formattedPercent)
    }
}

private struct WeatherEarStatus: View {
    let weather: WeatherService
    let onOpen: () -> Void

    var body: some View {
        let snapshot = weather.snapshot
        Button(action: onOpen) {
            HStack(spacing: 5) {
                Image(systemName: snapshot.conditionSymbol)
                    .font(.system(size: IslandDesignTokens.labelSize, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                Text(snapshot.isAvailable ? "\(snapshot.temperature)°" : "--°")
                    .font(.system(size: IslandDesignTokens.bodySize, weight: .semibold))
                    .monospacedDigit()
            }
            .foregroundStyle(IslandDesignTokens.primaryText)
            .frame(height: IslandDesignTokens.earControlHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(IslandInteractionButtonStyle())
        .help(snapshot.isAvailable ? "\(snapshot.locationName) \(snapshot.conditionText)" : "날씨")
        .accessibilityLabel(snapshot.isAvailable
            ? "\(snapshot.locationName) 날씨 \(snapshot.temperature)도 \(snapshot.conditionText)"
            : "날씨 정보 없음")
    }
}

private struct TimerEarStatus: View {
    let timer: TimerService
    let preparation: IslandPreparation
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 5) {
                Image(systemName: timer.phase == .completed ? "bell.fill" : "timer")
                    .font(.system(size: IslandDesignTokens.labelSize, weight: .semibold))
                Text(timer.phase == .completed ? "완료" : timer.formattedRemaining)
                    .font(.system(size: IslandDesignTokens.bodySize, weight: .semibold))
                    .monospacedDigit()
            }
            .foregroundStyle(tint)
            .frame(height: IslandDesignTokens.earControlHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(IslandPressStyle(base: IslandInteractionButtonStyle(), preparation: preparation, destination: .tab(.home)))
        .help("타이머")
        .accessibilityLabel("타이머 \(timer.formattedRemaining)")
    }

    private var tint: Color {
        if timer.showsUrgentCollapsedPresentation {
            return IslandDesignTokens.urgentTint
        }
        return timer.phase == .paused ? IslandDesignTokens.secondaryText : IslandDesignTokens.primaryText
    }
}

/// `파일 · 클립` text toggle with the active mode's count.
private struct ShelfModeEarToggle: View {
    let model: AppState

    var body: some View {
        HStack(spacing: 6) {
            modeButton(.files)
            Text("·")
                .font(.system(size: IslandDesignTokens.bodySize, weight: .semibold))
                .foregroundStyle(IslandDesignTokens.tertiaryText)
            modeButton(.clipboard)
        }
        .frame(height: IslandDesignTokens.earControlHeight)
    }

    private func modeButton(_ mode: ShelfSubMode) -> some View {
        let isSelected = model.shelfSubMode == mode
        let count = isSelected ? itemCount(for: mode) : 0
        return Button {
            guard model.shelfSubMode != mode else { return }
            withAnimation(IslandDesignTokens.spring) { model.shelfSubMode = mode }
        } label: {
            HStack(spacing: 4) {
                Text(mode.rawValue)
                    .foregroundStyle(isSelected ? IslandDesignTokens.primaryText : IslandDesignTokens.tertiaryText)
                if count > 0 {
                    Text("\(count)")
                        .monospacedDigit()
                        .foregroundStyle(IslandDesignTokens.secondaryText)
                }
            }
            .font(.system(size: IslandDesignTokens.bodySize, weight: .semibold))
            .frame(height: IslandDesignTokens.earControlHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(IslandPressStyle(base: IslandInteractionButtonStyle(), preparation: model.preparation, destination: .shelf(mode)))
        .accessibilityLabel(mode.rawValue)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func itemCount(for mode: ShelfSubMode) -> Int {
        switch mode {
        case .files:
            return model.shelf.items.count
        case .clipboard:
            let clipboard = model.clipboard
            guard model.settings.clipboardHistoryEnabled, !clipboard.isScreenLocked else { return 0 }
            return clipboard.items.count
        }
    }
}

/// One persistent surface; each edge owns its animation so the leading edge
/// departs first and the trailing edge catches up at the destination.
private struct TabSelectionIndicator: View {
    let tab: IslandExpandedTab
    @Environment(\.islandReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var index: CGFloat
    @State private var movingRight = true

    init(tab: IslandExpandedTab) {
        self.tab = tab
        _index = State(initialValue: CGFloat(IslandExpandedTab.allCases.firstIndex(of: tab) ?? 0))
    }

    var body: some View {
        Group {
            if #available(macOS 26, *), !reduceTransparency {
                Capsule().fill(.clear).glassEffect(.regular, in: .capsule)
            } else {
                Capsule().fill(IslandDesignTokens.selectedFill)
            }
        }
        .padding(.leading, index * EarMetrics.segmentWidth)
        .animation(reduceMotion ? IslandDesignTokens.reduceMotionAnimation :
            movingRight ? IslandDesignTokens.tabCapsuleTrailingEdgeSpring : IslandDesignTokens.tabCapsuleLeadingEdgeSpring, value: index)
        .padding(.trailing, CGFloat(IslandExpandedTab.allCases.count - 1) * EarMetrics.segmentWidth - index * EarMetrics.segmentWidth)
        .animation(reduceMotion ? IslandDesignTokens.reduceMotionAnimation :
            movingRight ? IslandDesignTokens.tabCapsuleLeadingEdgeSpring : IslandDesignTokens.tabCapsuleTrailingEdgeSpring, value: index)
        .frame(height: IslandDesignTokens.earControlHeight - EarMetrics.padding * 2)
        .onChange(of: tab) { _, next in
            let nextIndex = CGFloat(IslandExpandedTab.allCases.firstIndex(of: next) ?? 0)
            movingRight = nextIndex > index
            index = nextIndex
        }
    }
}
