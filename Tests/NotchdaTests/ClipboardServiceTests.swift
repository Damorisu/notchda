import AppKit
import CryptoKit
import Foundation
import Testing
@testable import Notchda

@Suite struct ClipboardServiceTests {
    @Test func testEncryptedClipboardStoreAndFiltering() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("NotchdaXCTestClipboard-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempDir) }

        let fileURL = tempDir.appendingPathComponent("clip.enc")
        let key = SymmetricKey(size: .bits256)
        let store = ClipboardEncryptedStore(fileURL: fileURL, keyProvider: { key })
        let pasteboard = NSPasteboard.withUniqueName()
        let settings = AppSettings.shared
        let prevEnabled = settings.clipboardHistoryEnabled
        defer { settings.clipboardHistoryEnabled = prevEnabled }

        settings.clipboardHistoryEnabled = true
        let service = ClipboardService(
            settings: settings,
            pasteboard: pasteboard,
            store: store,
            observeSystemEvents: false
        )

        #expect(service.ingestClipboardCandidate(rawText: "EncryptedToken-12345"))
        #expect(!service.ingestClipboardCandidate(
            rawText: "SecretPass",
            pasteboardTypeRawValues: ["org.nspasteboard.ConcealedType"]
        ))

        let rawDisk = try Data(contentsOf: fileURL)
        #expect(rawDisk.range(of: Data("EncryptedToken-12345".utf8)) == nil)
        #expect(try store.load().count == 1)
    }
}
