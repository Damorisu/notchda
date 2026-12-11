import AppKit
import CryptoKit
import Foundation
import Observation
import os

extension SelfCheck {
    static func checkClipboardHistoryAndEncryption(failures: inout [String]) {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("NotchdaSelfCheckClipboard-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempDir) }

        let encFileURL = tempDir.appendingPathComponent("clipboard-history.enc")
        let symmetricKey = SymmetricKey(size: .bits256)
        let store = ClipboardEncryptedStore(fileURL: encFileURL, keyProvider: { symmetricKey })
        let pasteboard = NSPasteboard.withUniqueName()

        let settings = AppSettings.shared
        let prevEnabled = settings.clipboardHistoryEnabled
        let prevPaused = settings.clipboardHistoryPaused
        let prevMaxItems = settings.clipboardMaxItems
        let prevRetention = settings.clipboardRetentionDays
        let prevExcluded = settings.clipboardExcludedBundleIDs
        defer {
            settings.clipboardHistoryEnabled = prevEnabled
            settings.clipboardHistoryPaused = prevPaused
            settings.clipboardMaxItems = prevMaxItems
            settings.clipboardRetentionDays = prevRetention
            settings.clipboardExcludedBundleIDs = prevExcluded
        }

        var simulatedNow = Date(timeIntervalSince1970: 1_700_000_000)
        settings.clipboardHistoryEnabled = false
        settings.clipboardHistoryPaused = false
        settings.clipboardMaxItems = 12
        settings.clipboardRetentionDays = 7
        settings.clipboardExcludedBundleIDs = ["com.agilebits.onepassword"]

        let service = ClipboardService(
            settings: settings,
            pasteboard: pasteboard,
            store: store,
            nowProvider: { simulatedNow },
            observeSystemEvents: false
        )
        expect(!service.isPolling, "clipboard does not poll before start", failures: &failures)
        service.start()
        expect(!service.isPolling, "disabled clipboard has no polling timer", failures: &failures)
        defer { service.stop() }

        // 1. Disabled by default until user opts in
        expect(
            !service.ingestClipboardCandidate(rawText: "ShouldNotRecordWhenDisabled"),
            "clipboard does not collect before opt-in activation",
            failures: &failures
        )
        expect(service.items.isEmpty, "clipboard history remains empty when disabled", failures: &failures)

        // 2. Enable and record text & link
        service.setEnabled(true)
        expect(service.isPolling, "enabled clipboard starts polling", failures: &failures)
        service.setPaused(true)
        expect(!service.isPolling, "paused clipboard removes its polling timer", failures: &failures)
        service.setPaused(false)
        expect(service.isPolling, "resumed clipboard restarts polling", failures: &failures)
        service.setScreenLockedForTesting(true)
        expect(!service.isPolling, "screen lock removes clipboard polling timer", failures: &failures)
        service.setScreenLockedForTesting(false)
        expect(service.isPolling, "unlock restores clipboard polling", failures: &failures)
        expect(
            service.ingestClipboardCandidate(rawText: "First secret note XYZ-98765"),
            "clipboard records plain text when enabled",
            failures: &failures
        )
        simulatedNow.addTimeInterval(5)
        expect(
            service.ingestClipboardCandidate(rawText: "https://developer.apple.com/documentation"),
            "clipboard records link when enabled",
            failures: &failures
        )
        expect(service.items.count == 2, "two clipboard items stored", failures: &failures)
        expect(service.items.first?.kind == .link, "URL classified as link and ordered most-recent first", failures: &failures)

        // 3. Concealed / transient / excluded app filtering
        expect(
            !service.ingestClipboardCandidate(
                rawText: "SuperSecretPassword",
                pasteboardTypeRawValues: ["org.nspasteboard.ConcealedType"]
            ),
            "concealed pasteboard type is ignored",
            failures: &failures
        )
        expect(
            !service.ingestClipboardCandidate(
                rawText: "TransientMacroText",
                pasteboardTypeRawValues: ["org.nspasteboard.TransientType"]
            ),
            "transient pasteboard type is ignored",
            failures: &failures
        )
        expect(
            !service.ingestClipboardCandidate(
                rawText: "VaultToken",
                sourceBundleID: "com.agilebits.onepassword"
            ),
            "excluded app bundle ID is ignored",
            failures: &failures
        )

        // 4. Self re-copy does not create duplicate entries
        if let firstItem = service.items.last {
            service.copyItemToClipboard(firstItem)
            let countBefore = service.items.count
            let ingestedSelf = service.ingestClipboardCandidate(
                rawText: firstItem.content,
                changeCount: pasteboard.changeCount
            )
            expect(!ingestedSelf && service.items.count == countBefore, "self re-copy is ignored", failures: &failures)
        }

        // 5. Pinning & screen-lock redaction
        if let noteItem = service.items.first(where: { $0.kind == .text }) {
            service.togglePin(noteItem)
            expect(service.items.first?.id == noteItem.id && service.items.first?.isPinned == true, "pinned item moves to top", failures: &failures)
        }

        service.setScreenLockedForTesting(true)
        expect(service.visibleItems.isEmpty, "screen lock hides clipboard items", failures: &failures)
        service.setScreenLockedForTesting(false)
        expect(service.visibleItems.count == 2, "screen unlock restores visible clipboard items", failures: &failures)

        // 6. Verify AES.GCM encryption on disk (no plaintext in file)
        if let diskData = try? Data(contentsOf: encFileURL) {
            let plaintextMarker = Data("XYZ-98765".utf8)
            expect(
                diskData.range(of: plaintextMarker) == nil,
                "encrypted store file on disk does not contain plaintext clipboard strings",
                failures: &failures
            )
            let reloaded = try? store.load()
            expect(reloaded?.count == 2, "encrypted store decrypts and reloads items accurately", failures: &failures)
        } else {
            failures.append("encrypted clipboard file was not written")
        }

        // 7. Expiration pruning (unpinned expire after 7 days; pinned survive until clearAll)
        simulatedNow.addTimeInterval(8 * 24 * 60 * 60)
        service.pruneExpiredAndExcessItems()
        expect(
            service.items.count == 1 && service.items.first?.isPinned == true,
            "expired unpinned items are pruned while pinned items survive",
            failures: &failures
        )

        // 8. Clear all removes pinned items too
        service.clearAll(includePinned: true)
        expect(service.items.isEmpty, "clearAll removes all items including pinned", failures: &failures)
    }

}
