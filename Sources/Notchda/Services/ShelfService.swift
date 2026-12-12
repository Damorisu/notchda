import AppKit
import Observation
import Foundation

struct ShelfItem: Identifiable, Equatable {
    let id: UUID
    let url: URL
    let name: String
    let sizeFormatted: String
    let isDirectory: Bool
    let dateAdded: Date
    var isPreview = false

    var icon: NSImage {
        if isPreview { return NSImage(systemSymbolName: "doc", accessibilityDescription: nil) ?? NSImage() }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icon.size = NSSize(width: 48, height: 48)
        return icon
    }

    static func == (lhs: ShelfItem, rhs: ShelfItem) -> Bool {
        lhs.id == rhs.id && lhs.url == rhs.url
    }
}

@Observable
final class ShelfService {
    private(set) var items: [ShelfItem] = []

    private let storageKey = "notchda.shelf.filePaths"
    private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useBytes, .useKB, .useMB, .useGB]
        return formatter
    }()

    private let defaults: UserDefaults
    private let inMemoryOnly: Bool

    init(inMemoryOnly: Bool = false, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.inMemoryOnly = inMemoryOnly
        if !inMemoryOnly { loadPersistedItems() }
    }

    func setPreviewItems() {
        guard inMemoryOnly else { return }
        items = (1...3).map { index in
            ShelfItem(id: UUID(), url: URL(fileURLWithPath: "/preview/Test File \(index).txt"),
                      name: "Test File \(index).txt", sizeFormatted: "12 KB",
                      isDirectory: false, dateAdded: Date(), isPreview: true)
        }
    }

    func addURLs(_ urls: [URL]) {
        guard !inMemoryOnly else { return }
        var addedAny = false
        var existingPaths = Set(items.map { $0.url.standardizedFileURL.path })

        for rawURL in urls {
            let url = rawURL.standardizedFileURL
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            guard existingPaths.insert(url.path).inserted else { continue }

            let name = url.lastPathComponent
            var isDir: ObjCBool = false
            FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
            let isDirectory = isDir.boolValue

            let sizeFormatted: String
            if isDirectory {
                if let contents = try? FileManager.default.contentsOfDirectory(atPath: url.path) {
                    sizeFormatted = "\(contents.count)개 항목"
                } else {
                    sizeFormatted = "폴더"
                }
            } else {
                let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
                let fileSize = (attrs?[.size] as? Int64) ?? 0
                sizeFormatted = Self.byteFormatter.string(fromByteCount: fileSize)
            }

            let item = ShelfItem(
                id: UUID(),
                url: url,
                name: name,
                sizeFormatted: sizeFormatted,
                isDirectory: isDirectory,
                dateAdded: Date()
            )

            items.insert(item, at: 0)
            addedAny = true
        }

        if addedAny {
            persistItems()
        }
    }

    func removeItem(id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items.remove(at: index)
        persistItems()
    }

    func clearAll() {
        items.removeAll()
        persistItems()
    }

    func openFile(url: URL) {
        guard !inMemoryOnly else { return }
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        NSWorkspace.shared.open(url)
    }

    func revealInFinder(url: URL) {
        guard !inMemoryOnly else { return }
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func persistItems() {
        guard !inMemoryOnly else { return }
        let paths = items.map { $0.url.path }
        defaults.set(paths, forKey: storageKey)
    }

    private func loadPersistedItems() {
        guard let paths = defaults.stringArray(forKey: storageKey) else { return }
        var loaded: [ShelfItem] = []

        for path in paths {
            let url = URL(fileURLWithPath: path).standardizedFileURL
            guard FileManager.default.fileExists(atPath: url.path) else { continue }

            let name = url.lastPathComponent
            var isDir: ObjCBool = false
            FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
            let isDirectory = isDir.boolValue

            let sizeFormatted: String
            if isDirectory {
                if let contents = try? FileManager.default.contentsOfDirectory(atPath: url.path) {
                    sizeFormatted = "\(contents.count)개 항목"
                } else {
                    sizeFormatted = "폴더"
                }
            } else {
                let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
                let fileSize = (attrs?[.size] as? Int64) ?? 0
                sizeFormatted = Self.byteFormatter.string(fromByteCount: fileSize)
            }

            let item = ShelfItem(
                id: UUID(),
                url: url,
                name: name,
                sizeFormatted: sizeFormatted,
                isDirectory: isDirectory,
                dateAdded: Date()
            )
            loaded.append(item)
        }

        self.items = loaded
    }
}
