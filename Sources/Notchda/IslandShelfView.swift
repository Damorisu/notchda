import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ShelfTabView: View {
    @ObservedObject var model: AppState
    @ObservedObject var shelf: ShelfService
    @ObservedObject var clipboard: ClipboardService
    @ObservedObject var settings: AppSettings
    let contentRevealProgress: CGFloat
    let onDropURLs: ([URL]) -> Void
    @State private var isDropTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if model.shelfSubMode == .files {
                if shelf.items.isEmpty {
                    emptyDropZone
                } else {
                    shelfItemsList
                }
            } else {
                ClipboardShelfView(
                    model: model,
                    clipboard: clipboard,
                    settings: settings
                )
            }
        }
        .padding(.horizontal, IslandDesignTokens.horizontalInset)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            if model.shelfSubMode != .files {
                model.shelfSubMode = .files
            }
            extractURLs(from: providers)
            return true
        }
    }

    private var emptyDropZone: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12)
                .strokeBorder(
                    style: StrokeStyle(lineWidth: 1, dash: [4, 4])
                )
                .foregroundStyle(isDropTargeted ? Color.white.opacity(0.45) : Color.white.opacity(0.12))
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(isDropTargeted ? Color.white.opacity(0.08) : Color.white.opacity(0.025))
                )

            HStack(spacing: 8) {
                Image(systemName: isDropTargeted ? "arrow.down.doc.fill" : "arrow.down.doc")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Color.white.opacity(isDropTargeted ? 0.85 : 0.40))

                Text(isDropTargeted ? "여기에 드롭" : "파일을 드롭해 임시 보관하거나 다른 앱으로 드래그하세요")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(isDropTargeted ? 0.90 : 0.50))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var shelfItemsList: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 8) {
                ForEach(shelf.items) { item in
                    ShelfItemCardView(
                        item: item,
                        onRemove: {
                            withAnimation(.easeOut(duration: 0.16)) {
                                shelf.removeItem(id: item.id)
                            }
                        },
                        onOpen: { shelf.openFile(url: item.url) },
                        onReveal: { shelf.revealInFinder(url: item.url) }
                    )
                }

                addMoreDropCard
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var addMoreDropCard: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(style: StrokeStyle(lineWidth: 0.8, dash: [3, 3]))
                .foregroundStyle(Color.white.opacity(0.15))
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.02)))

            Image(systemName: "plus")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.35))
        }
        .frame(width: 56, height: 96)
    }

    private func extractURLs(from providers: [NSItemProvider]) {
        var urls: [URL] = []
        let group = DispatchGroup()
        for provider in providers {
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url {
                    DispatchQueue.main.async {
                        urls.append(url)
                    }
                }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            if !urls.isEmpty {
                onDropURLs(urls)
            }
        }
    }
}

struct ClipboardShelfView: View {
    @ObservedObject var model: AppState
    @ObservedObject var clipboard: ClipboardService
    @ObservedObject var settings: AppSettings

    var body: some View {
        if !settings.clipboardHistoryEnabled {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 7) {
                    Image(systemName: "lock.shield")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color(red: 0.42, green: 0.76, blue: 1.0))
                    Text("클립보드 기록 시작하기")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.92))
                }

                Text("활성화 이후 복사한 텍스트·링크를 AES-GCM으로 암호화해 로컬에 보관합니다. 비밀번호 관리자의 concealed/transient 항목과 제외 앱은 건너뜁니다.")
                    .font(.system(size: 9.2))
                    .foregroundStyle(Color.white.opacity(0.58))
                    .lineLimit(3)

                HStack {
                    Button {
                        clipboard.enableHistory()
                    } label: {
                        Text("클립보드 기록 켜기")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(Color.black)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.white.opacity(0.92)))
                    }
                    .buttonStyle(.plain)

                    Spacer()
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 11)
                    .fill(Color.white.opacity(0.045))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11)
                            .stroke(Color.white.opacity(0.08), lineWidth: 0.6)
                    )
            )
        } else if clipboard.isScreenLocked {
            VStack(spacing: 6) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(Color.white.opacity(0.50))
                Text("화면이 잠겨 있어 클립보드 기록을 표시하지 않습니다")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.65))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.white.opacity(0.45))

                    TextField("클립보드 검색...", text: $clipboard.searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.white)

                    if !clipboard.searchQuery.isEmpty {
                        Button {
                            clipboard.searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 9.5))
                                .foregroundStyle(Color.white.opacity(0.45))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 7)
                        .fill(Color.white.opacity(0.06))
                )

                let items = clipboard.filteredItems
                if items.isEmpty {
                    VStack(spacing: 4) {
                        Text(clipboard.searchQuery.isEmpty ? "저장된 복사 기록이 없습니다" : "일치하는 항목이 없습니다")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Color.white.opacity(0.55))
                        Text("텍스트나 링크를 복사하면 여기에 표시됩니다")
                            .font(.system(size: 8.5))
                            .foregroundStyle(Color.white.opacity(0.36))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    HStack(spacing: 8) {
                        ScrollViewReader { scroller in
                            ScrollView(.vertical, showsIndicators: false) {
                                LazyVStack(spacing: 3.5) {
                                    ForEach(items) { item in
                                        let isSelected = (clipboard.selectedItem?.id ?? items.first?.id) == item.id
                                        HStack(spacing: 6) {
                                            Image(systemName: item.kind.symbolName)
                                                .font(.system(size: 9, weight: .medium))
                                                .foregroundStyle(
                                                    item.isPinned
                                                        ? Color.yellow.opacity(0.88)
                                                        : Color.white.opacity(0.52)
                                                )
                                                .frame(width: 12)

                                            Text(item.displayTitle)
                                                .font(.system(size: 9.2, weight: isSelected ? .semibold : .regular))
                                                .foregroundStyle(Color.white.opacity(isSelected ? 0.96 : 0.80))
                                                .lineLimit(1)

                                            Spacer(minLength: 2)

                                            Button {
                                                clipboard.togglePin(id: item.id)
                                            } label: {
                                                Image(systemName: item.isPinned ? "pin.fill" : "pin")
                                                    .font(.system(size: 8))
                                                    .foregroundStyle(
                                                        item.isPinned
                                                            ? Color.yellow.opacity(0.85)
                                                            : Color.white.opacity(0.32)
                                                    )
                                            }
                                            .buttonStyle(.plain)

                                            Button {
                                                clipboard.deleteItem(id: item.id)
                                            } label: {
                                                Image(systemName: "trash")
                                                    .font(.system(size: 8))
                                                    .foregroundStyle(Color.white.opacity(0.35))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 4)
                                        .background(
                                            RoundedRectangle(cornerRadius: 6)
                                                .fill(Color.white.opacity(isSelected ? 0.13 : 0.04))
                                        )
                                        .contentShape(Rectangle())
                                        .id(item.id)
                                        // The double tap must be declared first or the
                                        // single tap swallows it.
                                        .onTapGesture(count: 2) {
                                            clipboard.selectedItemID = item.id
                                            model.copyClipboardItem(item)
                                        }
                                        .onTapGesture {
                                            clipboard.selectedItemID = item.id
                                        }
                                    }
                                }
                            }
                            .onChange(of: clipboard.selectedItemID) { _, id in
                                guard let id else { return }
                                scroller.scrollTo(id)
                            }
                        }
                        .frame(width: 228)

                        if let activeItem = clipboard.selectedItem ?? items.first {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(activeItem.previewText)
                                    .font(.system(size: 9, design: activeItem.kind == .link ? .monospaced : .default))
                                    .foregroundStyle(Color.white.opacity(0.86))
                                    .lineLimit(4)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                                HStack(spacing: 4) {
                                    if let appName = activeItem.sourceAppName {
                                        Text(appName)
                                            .font(.system(size: 7.8))
                                            .foregroundStyle(Color.white.opacity(0.42))
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 2)
                                    Text("\(activeItem.characterCount)자")
                                        .font(.system(size: 7.8, design: .rounded))
                                        .foregroundStyle(Color.white.opacity(0.42))
                                }

                                HStack(spacing: 5) {
                                    Button {
                                        model.copyClipboardItem(activeItem)
                                    } label: {
                                        Text("복사")
                                            .font(.system(size: 8.8, weight: .semibold))
                                            .foregroundStyle(Color.black)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 3.5)
                                            .background(Capsule().fill(Color.white.opacity(0.92)))
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        model.pasteClipboardItem(activeItem)
                                    } label: {
                                        Text("붙여넣기")
                                            .font(.system(size: 8.8, weight: .semibold))
                                            .foregroundStyle(Color.white.opacity(0.90))
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 3.5)
                                            .background(Capsule().fill(Color.white.opacity(0.12)))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Color.white.opacity(0.045))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8)
                                            .stroke(Color.white.opacity(0.08), lineWidth: 0.5)
                                    )
                            )
                        }
                    }
                    .frame(maxHeight: .infinity)
                }
            }
        }
    }
}

struct ShelfItemCardView: View {
    let item: ShelfItem
    let onRemove: () -> Void
    let onOpen: () -> Void
    let onReveal: () -> Void

    @State private var isHovered = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 4) {
                Image(nsImage: item.icon)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 34, height: 34)
                    .padding(.top, 5)

                Text(item.name)
                    .font(.system(size: 9.2, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.92))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 4)

                Text(item.sizeFormatted)
                    .font(.system(size: 8, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.45))
                    .lineLimit(1)
            }
            .padding(.vertical, 5)
            .frame(width: 82, height: 96)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.white.opacity(isHovered ? 0.08 : 0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.white.opacity(isHovered ? 0.16 : 0.08), lineWidth: 0.5)
            )

            if isHovered {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.65))
                }
                .buttonStyle(.plain)
                .padding(4)
                .transition(.opacity)
            }
        }
        .frame(width: 82, height: 96)
        .onHover { isHovered = $0 }
        .pointingHandCursor()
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
        .help("\(item.name) (\(item.sizeFormatted))\n드래그하여 다른 앱으로 이동")
    }
}
