import AppKit
import CryptoKit
import Testing
@testable import Notchda

@MainActor
struct ReadmeDemoTests {
    @Test func testInMemoryDefaultsRemainIsolated() {
        let first = ReadmeDemoDefaults()
        let second = ReadmeDemoDefaults()
        first.register(defaults: ["level": 0.15, "enabled": false])
        first.set(0.95, forKey: "level")
        first.set(true, forKey: "enabled")
        #expect(first.double(forKey: "level") == 0.95)
        #expect(first.bool(forKey: "enabled"))
        #expect(second.object(forKey: "level") == nil)
    }

    @Test func testPreviewShelfNeverOpensOrLoadsUserFiles() {
        let shelf = ShelfService(inMemoryOnly: true)
        #expect(shelf.items.isEmpty)
        shelf.setPreviewItems()
        #expect(shelf.items.count == 3)
        #expect(shelf.items.allSatisfy { $0.isPreview && $0.name.hasPrefix("Test File") })
        shelf.addURLs([URL(fileURLWithPath: "/etc/hosts")])
        #expect(shelf.items.count == 3)
        shelf.clearAll()
        #expect(shelf.items.isEmpty)
    }

    @Test func testInMemoryClipsDoNotPersistOrWritePasteboard() throws {
        let defaults = ReadmeDemoDefaults()
        let settings = AppSettings(defaults: defaults)
        settings.clipboardHistoryEnabled = true
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let initialCount = pasteboard.changeCount
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = ClipboardEncryptedStore(fileURL: file, keyProvider: {
            Issue.record("In-memory clips must not request an encryption key")
            return SymmetricKey(size: .bits256)
        })
        let clips = ClipboardService(settings: settings, pasteboard: pasteboard, store: store,
                                     observeSystemEvents: false, inMemoryOnly: true)
        #expect(clips.ingestClipboardCandidate(rawText: "테스트 클립 1"))
        clips.copyItemToClipboard(try #require(clips.items.first))
        clips.start()
        #expect(!clips.isPolling)
        #expect(pasteboard.changeCount == initialCount)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        clips.clearAll()
    }

    @Test func testSceneDurationsIncludeOpeningHold() {
        #expect(ReadmeDemoScene.allCases.map(\.duration) == [10, 8, 7, 9, 7])
    }
}
