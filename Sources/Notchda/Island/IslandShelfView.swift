import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ShelfTabView: View {
    @Environment(\.auditImageRendering) private var auditImageRendering
    @Environment(\.islandReduceTransparency) private var reduceTransparency
    @Environment(\.islandContrast) private var contrast
    @Environment(\.islandSystemReduceMotion) private var systemReduceMotion
    let model: AppState
    let shelf: ShelfService
    let clipboard: ClipboardService
    let settings: AppSettings
    let onDropURLs: ([URL]) -> Void
    @State private var isDropTargeted = false

    private static let columnCount = 4
    private static let footerHeight: CGFloat = 28
    private static let gridHeight: CGFloat = NotchGeometry.contentHeight(for: .shelf)
        - IslandDesignTokens.bodyTopInset
        - IslandDesignTokens.contentInset
        - footerHeight
        - IslandDesignTokens.spacing

    /// One row of tall tiles fills the grid; from five tiles on, two rows
    /// fill it exactly and more files scroll.
    private static func tileHeight(itemCount: Int) -> CGFloat {
        let tileCount = itemCount + 1
        return tileCount <= columnCount
            ? gridHeight
            : (gridHeight - IslandDesignTokens.spacing) / 2
    }

    var body: some View {
        Group {
            switch model.shelfSubMode {
            case .files:
                if shelf.items.isEmpty {
                    emptyDropZone
                } else {
                    filesGrid
                }
            case .clipboard:
                ClipboardShelfView(
                    model: model,
                    clipboard: clipboard,
                    settings: settings
                )
            }
        }
        .transition(IslandDesignTokens.contentTransition)
        .padding(.horizontal, IslandDesignTokens.horizontalInset)
        .padding(.top, IslandDesignTokens.bodyTopInset)
        .padding(.bottom, IslandDesignTokens.contentInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            ShelfContextBackground(clipboard: model.shelfSubMode == .clipboard,
                                   targeted: isDropTargeted || model.auditDropTargeted,
                                   reduceMotion: settings.reduceMotion)
        }
        .modifier(ShelfDropInteraction(targeted: $isDropTargeted, model: model, receive: extractURLs))
    }

    private struct ShelfDropInteraction: ViewModifier {
        @Environment(\.auditImageRendering) private var auditImageRendering
        @Binding var targeted: Bool
        let model: AppState
        let receive: ([NSItemProvider]) -> Void

        func body(content: Content) -> some View {
            if auditImageRendering || model.isReadmeDemo {
                content
            } else {
                content.onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
                    model.shelfSubMode = .files
                    receive(providers)
                    return true
                }
            }
        }
    }

    private var emptyDropZone: some View {
        VStack(spacing: 8) {
            Image(systemName: isDropTargeted ? "arrow.down.doc.fill" : "arrow.down.doc")
                .font(.system(size: IslandDesignTokens.titleSize, weight: .medium))
                .foregroundStyle(isDropTargeted ? IslandDesignTokens.primaryText : Color.white.opacity(contrast == .increased ? 0.80 : 0.66))

            Text(isDropTargeted ? "놓아서 보관" : "파일을 여기에 놓기")
                .font(.system(size: IslandDesignTokens.bodySize, weight: .medium))
                .foregroundStyle(isDropTargeted ? IslandDesignTokens.primaryText : Color.white.opacity(contrast == .increased ? 0.88 : 0.78))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(dropTileBackground)
    }

    /// Four columns; the drop tile ends the grid and spans the free columns
    /// of the last row.
    private var filesGrid: some View {
        let items = shelf.items
        let tileHeight = Self.tileHeight(itemCount: items.count)
        let rows = stride(from: 0, to: items.count, by: Self.columnCount).map {
            Array(items[$0..<min($0 + Self.columnCount, items.count)])
        }
        let lastRowIsFull = rows.last?.count == Self.columnCount
        let grid = Grid(horizontalSpacing: IslandDesignTokens.spacing, verticalSpacing: IslandDesignTokens.spacing) {
            ForEach(rows.indices, id: \.self) { index in
                GridRow {
                    ForEach(rows[index]) { item in
                        fileTile(item, iconSize: tileHeight > 120 ? 48 : 32)
                            .frame(height: tileHeight)
                    }
                    if index == rows.count - 1, !lastRowIsFull {
                        addMoreDropTile
                            .frame(height: tileHeight)
                            .gridCellColumns(Self.columnCount - rows[index].count)
                    }
                }
            }
            if lastRowIsFull {
                GridRow {
                    addMoreDropTile
                        .frame(height: tileHeight)
                        .gridCellColumns(Self.columnCount)
                }
            }
        }
        return VStack(spacing: IslandDesignTokens.spacing) {
            Group {
                if auditImageRendering { grid }
                else { ScrollView(.vertical, showsIndicators: false) { grid } }
            }
            .frame(maxHeight: .infinity, alignment: .top)

            HStack {
                Spacer(minLength: 0)
                Button {
                    withAnimation(systemReduceMotion || settings.reduceMotion ? nil : .easeOut(duration: 0.16)) {
                        shelf.clearAll()
                    }
                } label: {
                    Text("비우기")
                        .font(.system(size: IslandDesignTokens.labelSize, weight: .medium))
                        .foregroundStyle(IslandTextStyle.secondary)
                        .padding(.horizontal, 10)
                        .frame(height: Self.footerHeight)
                        .background(Capsule().fill(reduceTransparency ? Color(red: 24/255, green: 26/255, blue: 31/255) : .black.opacity(0.48)))
                        .overlay(Capsule().strokeBorder(.white.opacity(contrast == .increased ? 0.45 : reduceTransparency ? 0.18 : 0.14), lineWidth: contrast == .increased || reduceTransparency ? 1 : 0.5))
                        .contentShape(Capsule())
                }
                .buttonStyle(IslandInteractionButtonStyle())
                .help("보관한 파일 모두 비우기")
            }
            .frame(height: Self.footerHeight)
        }
    }

    private func fileTile(_ item: ShelfItem, iconSize: CGFloat) -> some View {
        ShelfItemCardView(
            item: item,
            onRemove: {
                withAnimation(systemReduceMotion || settings.reduceMotion ? nil : .easeOut(duration: 0.16)) {
                    shelf.removeItem(id: item.id)
                }
            },
            onOpen: { shelf.openFile(url: item.url) },
            onReveal: { shelf.revealInFinder(url: item.url) },
            iconSize: iconSize
        )
    }

    private var addMoreDropTile: some View {
        Image(systemName: "plus")
            .font(.system(size: IslandDesignTokens.titleSize, weight: .medium))
            .foregroundStyle(isDropTargeted ? IslandDesignTokens.primaryText : Color.white.opacity(contrast == .increased ? 0.80 : 0.66))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(dropTileBackground)
            .help("파일을 끌어다 놓기")
    }

    private var dropTileBackground: some View {
        let shape = RoundedRectangle(cornerRadius: IslandDesignTokens.cardRadius, style: .continuous)
        return shape
            .fill(.black.opacity(isDropTargeted || contrast == .increased ? 0.42 : 0.24))
            .overlay(
                shape.strokeBorder(
                    contrast == .increased ? .white.opacity(0.42) : isDropTargeted ? IslandDesignTokens.emphasizedBorder : IslandDesignTokens.subtleBorder,
                    style: StrokeStyle(lineWidth: 1, dash: [4, 4])
                )
            )
    }

    private func extractURLs(from providers: [NSItemProvider]) {
        Task {
            let urls = await providers.loadFileURLs()
            if !urls.isEmpty { onDropURLs(urls) }
        }
    }
}

struct ClipboardShelfView: View {
    @Environment(\.islandContrast) private var contrast
    @Environment(\.islandReduceTransparency) private var reduceTransparency
    @Environment(\.auditImageRendering) private var auditImageRendering
    let model: AppState
    @Bindable var clipboard: ClipboardService
    let settings: AppSettings

    private static let searchHeight: CGFloat = 28
    private static let listWidth: CGFloat = 212

    var body: some View {
        if !settings.clipboardHistoryEnabled {
            disabledState
        } else if clipboard.isScreenLocked {
            messageState(symbol: "lock.fill", text: "화면이 잠겨 있어 숨겼습니다")
        } else {
            VStack(spacing: IslandDesignTokens.spacing) {
                searchCapsule

                let items = clipboard.filteredItems
                if items.isEmpty {
                    messageState(
                        symbol: clipboard.searchQuery.isEmpty ? "doc.on.clipboard" : "magnifyingglass",
                        text: clipboard.searchQuery.isEmpty ? "복사 기록 없음" : "일치하는 항목 없음"
                    )
                } else {
                    HStack(alignment: .top, spacing: IslandDesignTokens.spacing) {
                        historyList(items)
                            .padding(0)
                            .frame(width: Self.listWidth)

                        if let activeItem = clipboard.selectedItem ?? items.first {
                            preview(activeItem)
                        }
                    }
                    .frame(maxHeight: .infinity)
                }
            }
        }
    }

    private var searchCapsule: some View {
        let isPaused = settings.clipboardHistoryPaused
        return HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: IslandDesignTokens.labelSize, weight: .medium))
                .foregroundStyle(IslandTextStyle.tertiary)

            if auditImageRendering {
                Text(clipboard.searchQuery.isEmpty ? (isPaused ? "기록 일시정지됨" : "검색") : clipboard.searchQuery)
                    .font(.system(size: IslandDesignTokens.bodySize))
                    .foregroundStyle(IslandTextStyle.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ZStack(alignment: .leading) {
                    if clipboard.searchQuery.isEmpty {
                        Text(isPaused ? "기록 일시정지됨" : "검색")
                            .font(.system(size: IslandDesignTokens.bodySize))
                            .foregroundStyle(IslandTextStyle.tertiary)
                            .allowsHitTesting(false)
                    }
                    TextField("", text: $clipboard.searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: IslandDesignTokens.bodySize))
                        .foregroundStyle(IslandDesignTokens.primaryText)
                        .accessibilityLabel("검색")
                }
            }

            if !clipboard.searchQuery.isEmpty {
                capsuleIcon("xmark.circle.fill", help: "검색어 지우기") {
                    clipboard.searchQuery = ""
                }
            }

            capsuleIcon(
                isPaused ? "play.fill" : "pause.fill",
                help: isPaused ? "기록 재개" : "기록 일시정지",
                isActive: isPaused
            ) {
                clipboard.togglePause()
            }

            capsuleIcon("trash", help: "비우기 (고정 항목은 남김)") {
                clipboard.clearAll(includePinned: false)
            }
            .disabled(clipboard.items.allSatisfy(\.isPinned))
        }
        .padding(.leading, 11)
        .padding(.trailing, 9)
        .frame(height: Self.searchHeight)
        .background(Capsule().fill(reduceTransparency ? Color(red: 24/255, green: 26/255, blue: 31/255) : .black.opacity(0.34)))
        .overlay(Capsule().strokeBorder(contrast == .increased ? .white.opacity(0.45) : IslandDesignTokens.hairline, lineWidth: contrast == .increased ? 1 : 0.5))
    }

    private func capsuleIcon(
        _ symbol: String,
        help: String,
        isActive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: IslandDesignTokens.captionSize, weight: .semibold))
                .foregroundStyle(isActive ? IslandDesignTokens.primaryText : Color.white.opacity(contrast == .increased ? 0.80 : 0.66))
                .frame(width: 18, height: 18)
                .contentShape(Circle())
        }
        .buttonStyle(IslandInteractionButtonStyle(shape: Circle(), minHitSize: CGSize(width: 22, height: 22)))
        .help(help)
        .accessibilityLabel(help)
    }

    @ViewBuilder private func historyList(_ items: [ClipboardHistoryItem]) -> some View {
        if auditImageRendering {
            VStack(spacing: 4) { historyRows(Array(items.prefix(5)), selectedID: clipboard.selectedItem?.id ?? items.first?.id) }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        } else {
            interactiveHistoryList(items)
        }
    }

    private func interactiveHistoryList(_ items: [ClipboardHistoryItem]) -> some View {
        let selectedID = clipboard.selectedItem?.id ?? items.first?.id
        return ScrollViewReader { scroller in
            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(spacing: 4) { historyRows(items, selectedID: selectedID) }
            }
            .qaControl("clip-list")
            .onChange(of: clipboard.selectedItemID) { _, id in
                guard let id else { return }
                scroller.scrollTo(id)
            }
        }
    }

    private func historyRows(_ items: [ClipboardHistoryItem], selectedID: UUID?) -> some View {
        ForEach(items) { item in
            ClipboardRowView(
                item: item,
                isSelected: selectedID == item.id,
                onSelect: { clipboard.selectedItemID = item.id },
                onCopy: {
                    clipboard.selectedItemID = item.id
                    model.copyClipboardItem(item)
                },
                onTogglePin: { clipboard.togglePin(id: item.id) },
                onDelete: { clipboard.deleteItem(id: item.id) }
            )
            .id(item.id)
            .qaControl("clip-\(items.firstIndex(where: { $0.id == item.id }) ?? 0)")
        }
    }

    private func preview(_ item: ClipboardHistoryItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(item.previewText)
                .font(.system(
                    size: IslandDesignTokens.labelSize,
                    design: item.kind == .link ? .monospaced : .default
                ))
                .foregroundStyle(IslandDesignTokens.primaryText)
                .lineLimit(5)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            HStack(spacing: 4) {
                if let appName = item.sourceAppName {
                    Text(appName)
                        .lineLimit(1)
                }
                Spacer(minLength: 2)
                Text("\(item.characterCount)자")
                    .monospacedDigit()
            }
            .font(.system(size: IslandDesignTokens.captionSize))
            .foregroundStyle(IslandTextStyle.tertiary)

            HStack(spacing: 8) {
                previewButton("복사", prominent: true) {
                    model.copyClipboardItem(item)
                }
                previewButton("붙여넣기", prominent: false) {
                    model.pasteClipboardItem(item)
                }
            }
            .islandControlGroup()
        }
        .padding(6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .islandCard(topOpacity: 0.50, bottomOpacity: 0.42)
        .shadow(color: .black.opacity(0.28), radius: 2, y: 1)
    }

    private func previewButton(_ title: String, prominent: Bool, action: @escaping () -> Void) -> some View {
        IslandCapsuleButton(title: title, prominent: prominent, height: 28, cornerRadius: 8, action: action)
            .qaControl(title == "복사" ? "clip-copy" : "clip-paste")
    }

    private var disabledState: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: "lock.shield")
                    .font(.system(size: IslandDesignTokens.bodySize, weight: .semibold))
                Text("복사 기록 꺼짐")
                    .font(.system(size: IslandDesignTokens.bodySize, weight: .semibold))
            }
            .foregroundStyle(IslandDesignTokens.primaryText)

            Text("복사한 텍스트와 링크를 암호화해 이 Mac에만 보관합니다. 암호 항목과 제외한 앱은 건너뜁니다.")
                .font(.system(size: IslandDesignTokens.labelSize))
                .foregroundStyle(IslandTextStyle.secondary)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                clipboard.enableHistory()
            } label: {
                Text("켜기")
                    .font(.system(size: IslandDesignTokens.labelSize, weight: .semibold))
                    .foregroundStyle(Color.black)
                    .padding(.horizontal, 14)
                    .frame(height: 24)
                    .background(Capsule().fill(IslandDesignTokens.primaryText))
            }
            .buttonStyle(IslandInteractionButtonStyle())
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .islandCard()
    }

    private func messageState(symbol: String, text: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: IslandDesignTokens.titleSize, weight: .medium))
                .foregroundStyle(IslandTextStyle.tertiary)
            Text(text)
                .font(.system(size: IslandDesignTokens.bodySize, weight: .medium))
                .foregroundStyle(IslandTextStyle.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ClipboardRowView: View {
    @Environment(\.islandReduceTransparency) private var reduceTransparency
    @Environment(\.islandContrast) private var contrast
    let item: ClipboardHistoryItem
    let isSelected: Bool
    let onSelect: () -> Void
    let onCopy: () -> Void
    let onTogglePin: () -> Void
    let onDelete: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: item.kind.symbolName)
                .font(.system(size: IslandDesignTokens.captionSize, weight: .medium))
                .foregroundStyle(isSelected ? Color.white.opacity(contrast == .increased ? 0.88 : 0.78) : Color.white.opacity(contrast == .increased ? 0.80 : 0.66))
                .frame(width: 12)

            Text(item.displayTitle)
                .font(.system(size: IslandDesignTokens.labelSize, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? IslandDesignTokens.primaryText : .white.opacity(contrast == .increased ? 0.88 : 0.78))
                .lineLimit(1)

            Spacer(minLength: 2)

            if isHovered || isSelected || item.isPinned {
                rowIcon(item.isPinned ? "pin.fill" : "pin", help: item.isPinned ? "고정 해제" : "고정", action: onTogglePin)
                    .foregroundStyle(item.isPinned ? IslandDesignTokens.primaryText : Color.white.opacity(contrast == .increased ? 0.80 : 0.66))
            }
            if isHovered || isSelected {
                rowIcon("trash", help: "삭제", action: onDelete)
                    .foregroundStyle(IslandTextStyle.tertiary)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(
            RoundedRectangle(cornerRadius: IslandDesignTokens.innerRadius, style: .continuous)
                .fill(reduceTransparency ? Color(red: 24/255, green: 26/255, blue: 31/255) : .black.opacity(contrast == .increased ? 0.66 : isSelected ? 0.56 : 0.48))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(isSelected ? 0.12 : 0)))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(reduceTransparency ? 0.18 : contrast == .increased ? 0.42 : isSelected ? 0.26 : 0), lineWidth: 1))
        )
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onHover { isHovered = $0 }
        // The double tap must be declared first or the single tap swallows it.
        .onTapGesture(count: 2, perform: onCopy)
        .onTapGesture(perform: onSelect)
        .modifier(IslandRowFeedback(cornerRadius: 10))
        .modifier(IslandKeyboardFocus(shape: RoundedRectangle(cornerRadius: 10, style: .continuous)))
        .onKeyPress(.return) { onSelect(); return .handled }
        .accessibilityLabel(item.displayTitle)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { onSelect() }
        .accessibilityAction(named: "복사", onCopy)
    }

    private func rowIcon(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: IslandDesignTokens.captionSize, weight: .medium))
                .frame(width: 14, height: 14)
                .contentShape(Circle())
        }
        .buttonStyle(IslandInteractionButtonStyle(shape: Circle(), minHitSize: CGSize(width: 22, height: 22)))
        .help(help)
        .accessibilityLabel(help)
    }
}

struct ShelfItemCardView: View {
    @Environment(\.islandContrast) private var contrast
    let item: ShelfItem
    let onRemove: () -> Void
    let onOpen: () -> Void
    let onReveal: () -> Void
    var iconSize: CGFloat = 32

    @State private var isHovered = false

    var body: some View {
        VStack(spacing: 3) {
            Image(nsImage: item.icon)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: iconSize, height: iconSize)
                .padding(.bottom, iconSize > 32 ? 6 : 3)

            Text(item.name)
                .font(.system(size: IslandDesignTokens.labelSize, weight: .medium))
                .foregroundStyle(IslandDesignTokens.primaryText)
                .lineLimit(1)
                .truncationMode(.middle)

            Text(item.sizeFormatted)
                .font(.system(size: IslandDesignTokens.captionSize))
                .monospacedDigit()
                .foregroundStyle(IslandTextStyle.tertiary)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .islandCard(
            fill: .black.opacity(isHovered ? 0.38 : 0.48),
            stroke: isHovered ? IslandDesignTokens.subtleBorder : IslandDesignTokens.hairline
        )
        .overlay(alignment: .topTrailing) {
            if isHovered {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: IslandDesignTokens.bodySize, weight: .medium))
                        .foregroundStyle(IslandTextStyle.secondary)
                }
                .buttonStyle(IslandInteractionButtonStyle(shape: Circle(), minHitSize: CGSize(width: 20, height: 20)))
                .padding(5)
                .help("제거")
                .transition(.opacity)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: IslandDesignTokens.cardRadius, style: .continuous))
        .onHover { isHovered = $0 }
        .modifier(IslandRowFeedback(cornerRadius: 14))
        .modifier(IslandKeyboardFocus(shape: RoundedRectangle(cornerRadius: 14, style: .continuous)))
        .onKeyPress(.return) { onOpen(); return .handled }
        .accessibilityLabel(item.name)
        .accessibilityAction(named: "열기", onOpen)
        .accessibilityAction(named: "제거", onRemove)
        .onDrag {
            NSItemProvider(object: item.url as NSURL)
        }
        .onTapGesture(count: 2, perform: onOpen)
        .contextMenu {
            Button("열기") { onOpen() }
            Button("Finder에서 보기") { onReveal() }
            Divider()
            Button("보관함에서 제거") { onRemove() }
        }
        .help("\(item.name) (\(item.sizeFormatted))\n드래그해서 다른 앱으로 옮기기")
    }
}
