import AppKit
import CryptoKit
import Foundation
import Testing
@testable import Notchda

@Suite struct NotchGeometryTests {
    @Test func testInfersPhysicalNotchFromAuxiliaryAreas() {
        let frame = NSRect(x: 0, y: 0, width: 1_512, height: 982)
        let left = NSRect(x: 0, y: 948, width: 660, height: 34)
        let right = NSRect(x: 852, y: 948, width: 660, height: 34)

        let geometry = NotchGeometry.calculate(
            screenFrame: frame,
            safeTop: 34,
            auxiliaryLeft: left,
            auxiliaryRight: right
        )

        #expect(geometry.hasPhysicalNotch)
        #expect(geometry.physicalNotchWidth == 192)
        #expect(geometry.physicalNotchHeight == 34)
        #expect(geometry.panelFrame(for: .collapsed).maxY == frame.maxY)
    }

    @Test func testUsesFloatingPillWithoutNotch() {
        let frame = NSRect(x: 1_512, y: 0, width: 1_920, height: 1_080)
        let geometry = NotchGeometry.calculate(
            screenFrame: frame,
            safeTop: 0,
            auxiliaryLeft: nil,
            auxiliaryRight: nil
        )

        #expect(!geometry.hasPhysicalNotch)
        #expect(geometry.size(for: .collapsed) == NSSize(width: 176, height: 38))
        #expect(geometry.panelFrame(for: .collapsed).maxY == frame.maxY - 8)
    }

    @Test func testRejectsSafeAreaWithoutMeaningfulGap() {
        let geometry = NotchGeometry.calculate(
            screenFrame: NSRect(x: 0, y: 0, width: 1_000, height: 700),
            safeTop: 30,
            auxiliaryLeft: NSRect(x: 0, y: 670, width: 490, height: 30),
            auxiliaryRight: NSRect(x: 510, y: 670, width: 490, height: 30)
        )
        #expect(!geometry.hasPhysicalNotch)
    }

    @Test func testUsesSixteenInchFallbackWhenAuxiliaryAreasTemporarilyDisappear() {
        let geometry = NotchGeometry.calculate(
            screenFrame: NSRect(x: 0, y: 0, width: 1_728, height: 1_117),
            safeTop: 32,
            auxiliaryLeft: nil,
            auxiliaryRight: nil
        )

        #expect(geometry.hasPhysicalNotch)
        #expect(geometry.physicalNotchWidth == 185)
        #expect(geometry.physicalNotchHeight == 32)
        #expect(geometry.size(for: .collapsed).width == 185)
        #expect(geometry.size(for: .collapsed, mediaActive: true).width == 255)
        let idleFrame = geometry.panelFrame(for: .collapsed)
        let playingFrame = geometry.panelFrame(for: .collapsed, mediaActive: true)
        #expect(idleFrame.midX == playingFrame.midX)
        #expect(idleFrame.minX - playingFrame.minX == 35)
        #expect(playingFrame.maxX - idleFrame.maxX == 35)
        #expect(geometry.headerHeight == 32)
    }

    @Test func testUsesFourteenInchFallbackWhenAuxiliaryAreasTemporarilyDisappear() {
        let geometry = NotchGeometry.calculate(
            screenFrame: NSRect(x: 0, y: 0, width: 1_512, height: 982),
            safeTop: 34,
            auxiliaryLeft: nil,
            auxiliaryRight: nil
        )

        #expect(geometry.hasPhysicalNotch)
        #expect(geometry.physicalNotchWidth == 192)
        #expect(geometry.physicalNotchHeight == 34)
        #expect(geometry.size(for: .collapsed).width == 192)
    }

    @Test func testTailorsExpandedHeightPerActiveTab() {
        let geometry = NotchGeometry.calculate(
            screenFrame: NSRect(x: 0, y: 0, width: 1_512, height: 982),
            safeTop: 34,
            auxiliaryLeft: nil,
            auxiliaryRight: nil
        )

        let homeSize = geometry.size(for: .expanded, activeTab: .home)
        let mediaSize = geometry.size(for: .expanded, activeTab: .media)
        let shelfSize = geometry.size(for: .expanded, activeTab: .shelf)

        #expect(homeSize == NSSize(width: 480, height: 34 + 238))
        #expect(mediaSize == NSSize(width: 480, height: 34 + 156))
        #expect(shelfSize == NSSize(width: 480, height: 34 + 214))
        #expect(mediaSize.height < homeSize.height)
    }

    @Test func testHeaderBandFollowsTheNotchOrFallsBackToThirtyPoints() {
        let notched = NotchGeometry.calculate(
            screenFrame: NSRect(x: 0, y: 0, width: 1_512, height: 982),
            safeTop: 34,
            auxiliaryLeft: nil,
            auxiliaryRight: nil
        )
        let notchless = NotchGeometry.calculate(
            screenFrame: NSRect(x: 0, y: 0, width: 1_920, height: 1_080),
            safeTop: 0,
            auxiliaryLeft: nil,
            auxiliaryRight: nil
        )

        #expect(notched.headerHeight == 34)
        #expect(notchless.headerHeight == 30)
        for tab in IslandExpandedTab.allCases {
            let body = NotchGeometry.contentHeight(for: tab)
            #expect(notched.size(for: .expanded, activeTab: tab).height == 34 + body)
            #expect(notchless.size(for: .expanded, activeTab: tab).height == 30 + body)
        }
    }

    @Test func testHeaderEarsStayClearOfTheCameraCutout() {
        let inset = IslandDesignTokens.horizontalInset
        let width = NotchGeometry.expandedWidth
        for (notchWidth, notchHeight) in [(CGFloat(192), CGFloat(34)), (185, 32)] {
            let geometry = NotchGeometry(
                screenFrame: NSRect(x: 0, y: 0, width: 1_512, height: 982),
                hasPhysicalNotch: true,
                physicalNotchWidth: notchWidth,
                physicalNotchHeight: notchHeight
            )
            let ears = geometry.earRects(panelWidth: width, sideInset: inset)
            let bounds = CGRect(origin: .zero, size: geometry.size(for: .expanded))
            let cutout = try! #require(geometry.hardwareCutoutRect(in: bounds))

            #expect(!ears.left.intersects(cutout))
            #expect(!ears.right.intersects(cutout))
            #expect(ears.left.minX == inset)
            #expect(ears.right.maxX == width - inset)
            #expect(ears.left.width == ears.right.width)
            #expect(ears.left.height == notchHeight)
        }

        let notchless = NotchGeometry.fallback
        let ears = notchless.earRects(panelWidth: width, sideInset: inset)
        #expect(ears.left.height == 30)
        #expect(ears.left.maxX < width / 2 && ears.right.minX > width / 2)
    }
}

@Suite struct TabSwipeTests {
    @Test func testTabAdjacencyFollowsHeaderOrderWithoutWrapping() {
        #expect(IslandExpandedTab.home.adjacent(1) == .media)
        #expect(IslandExpandedTab.media.adjacent(1) == .shelf)
        #expect(IslandExpandedTab.media.adjacent(-1) == .home)
        #expect(IslandExpandedTab.shelf.adjacent(-1) == .media)
        #expect(IslandExpandedTab.home.adjacent(-1) == nil)
        #expect(IslandExpandedTab.shelf.adjacent(1) == nil)
    }

    @Test func testHorizontalSwipeSwitchesOncePastTheThreshold() {
        var swipe = TabSwipeTracker()
        #expect(swipe.consume(phase: .began, momentumPhase: [], fingerDeltaX: -15, deltaY: 0).flatMap(IslandExpandedTab.media.adjacent) == nil)
        #expect(swipe.consume(phase: .changed, momentumPhase: [], fingerDeltaX: -20, deltaY: 2).flatMap(IslandExpandedTab.media.adjacent) == nil)
        #expect(swipe.consume(phase: .changed, momentumPhase: [], fingerDeltaX: -6, deltaY: 0).flatMap(IslandExpandedTab.media.adjacent) == .shelf)
        // The same gesture keeps moving but never switches again.
        #expect(swipe.consume(phase: .changed, momentumPhase: [], fingerDeltaX: -120, deltaY: 0).flatMap(IslandExpandedTab.shelf.adjacent) == nil)
        #expect(swipe.consume(phase: .changed, momentumPhase: [], fingerDeltaX: 200, deltaY: 0).flatMap(IslandExpandedTab.shelf.adjacent) == nil)
        #expect(swipe.consume(phase: .ended, momentumPhase: [], fingerDeltaX: 0, deltaY: 0).flatMap(IslandExpandedTab.shelf.adjacent) == nil)
        // Momentum after the fingers lift is ignored.
        #expect(swipe.consume(phase: [], momentumPhase: .began, fingerDeltaX: -80, deltaY: 0).flatMap(IslandExpandedTab.shelf.adjacent) == nil)
        #expect(swipe.consume(phase: [], momentumPhase: .changed, fingerDeltaX: -80, deltaY: 0).flatMap(IslandExpandedTab.shelf.adjacent) == nil)

        // A new gesture to the right goes back one tab.
        #expect(swipe.consume(phase: .began, momentumPhase: [], fingerDeltaX: 30, deltaY: 0).flatMap(IslandExpandedTab.shelf.adjacent) == nil)
        #expect(swipe.consume(phase: .changed, momentumPhase: [], fingerDeltaX: 12, deltaY: 0).flatMap(IslandExpandedTab.shelf.adjacent) == .media)
    }

    @Test func testShortAndVerticalGesturesNeverSwitchTabs() {
        var swipe = TabSwipeTracker()
        #expect(swipe.consume(phase: .began, momentumPhase: [], fingerDeltaX: 20, deltaY: 0) == nil)
        #expect(swipe.consume(phase: .changed, momentumPhase: [], fingerDeltaX: 19, deltaY: 0) == nil)
        #expect(swipe.consume(phase: .ended, momentumPhase: [], fingerDeltaX: 0, deltaY: 0) == nil)

        // Vertical-dominant from the start: horizontal drift later does not count.
        #expect(swipe.consume(phase: .began, momentumPhase: [], fingerDeltaX: 3, deltaY: 12) == nil)
        #expect(swipe.axis == .vertical)
        #expect(swipe.consume(phase: .changed, momentumPhase: [], fingerDeltaX: 60, deltaY: 4) == nil)

        // Mouse wheels have no gesture phase and never switch tabs.
        swipe.reset()
        #expect(swipe.consume(phase: [], momentumPhase: [], fingerDeltaX: 100, deltaY: 0) == nil)
    }

    @Test func testEdgeTabsAbsorbTheSwipeWithoutSwitching() {
        var swipe = TabSwipeTracker()
        #expect(swipe.consume(phase: .began, momentumPhase: [], fingerDeltaX: 50, deltaY: 0).flatMap(IslandExpandedTab.home.adjacent) == nil)
        #expect(swipe.consume(phase: .changed, momentumPhase: [], fingerDeltaX: -100, deltaY: 0).flatMap(IslandExpandedTab.home.adjacent) == nil)
    }
}

@Suite struct VolumeHUDTests {
    @Test func testScrollStepChangesVolumeAndHUDExpires() async {
        let suite = "notchda.tests.hud.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        let backend = VisualAuditHardwareBackend()
        backend.audio.volume = 0.5
        let hardware = HardwareControlService(backend: backend, observeSystemNotifications: false)
        hardware.start()
        let store = ClipboardEncryptedStore(
            fileURL: FileManager.default.temporaryDirectory
                .appendingPathComponent("NotchdaHUDTest-\(UUID().uuidString).enc"),
            keyProvider: { SymmetricKey(size: .bits256) }
        )
        let model = AppState(
            settings: settings,
            nowPlaying: NowPlayingService(autoStart: false),
            calendar: CalendarService(customEventFetcher: { _, _ in [] }),
            weather: WeatherService(fixedSnapshot: .unavailable),
            timer: TimerService(
                defaults: defaults,
                persistenceKey: "tests.hud.timer",
                soundEffectRunner: {},
                observeWorkspaceWake: false
            ),
            hardware: hardware,
            clipboard: ClipboardService(settings: settings, store: store, observeSystemEvents: false),
            desktopContextProvider: { _ in false }
        )
        model.volumeHUDDuration = 0.3

        model.stepVolumeFromScroll(by: 1)
        #expect(model.isVolumeHUDVisible)
        #expect(abs(hardware.audioOutput.level - 0.51) <= 0.0001)

        try? await Task.sleep(for: .milliseconds(200))
        // Extend past the original deadline.
        model.stepVolumeFromScroll(by: 1)
        #expect(model.isVolumeHUDVisible)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(model.isVolumeHUDVisible)
        #expect(await eventually(timeout: 1) { !model.isVolumeHUDVisible })
    }
}

@Suite struct NowPlayingParsingTests {
    @Test func testParsesYouTubeMusicTrack() throws {
        let envelope: [String: Any] = [
            "type": "data",
            "diff": false,
            "payload": [
                "title": "Test Track",
                "artist": "Test Artist",
                "album": "Test Album",
                "bundleIdentifier": "com.google.Chrome.app.cinhimbnkkaeohfgghhklpknlkffjgod",
                "playing": true,
                "durationMicros": 180_000_000,
                "elapsedTimeMicros": 30_000_000,
                "timestampEpochMicros": 1_000_000,
                "playbackRate": 1
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: envelope)
        let track = try #require(try NowPlayingService.decodeStreamLine(data))

        #expect(track.title == "Test Track")
        #expect(track.artist == "Test Artist")
        #expect(track.duration == 180)
        #expect(track.isPlaying)
        #expect(track.sourceName == "YouTube Music")
    }

    @Test func testTreatsEmptyPayloadAsNoMedia() throws {
        let data = Data(#"{"type":"data","diff":false,"payload":{}}"#.utf8)
        #expect(try NowPlayingService.decodeStreamLine(data) == nil)
        #expect(try NowPlayingService.decodeSnapshotData(Data("null".utf8)) == nil)
    }

    @Test func testDecodesOneShotArtworkRefreshSnapshot() throws {
        let data = try JSONSerialization.data(withJSONObject: [
            "title": "Recovered Cover",
            "artist": "Artist",
            "contentItemIdentifier": "recovered-item",
            "playing": true
        ])
        let track = try #require(try NowPlayingService.decodeSnapshotData(data))
        #expect(track.title == "Recovered Cover")
        #expect(track.logicalIdentifier.split(separator: "\u{1E}").last.map(String.init) == "Recovered Cover")
    }

    @Test func testRecognizesMediaSourceAcrossParentBundleIdentifiers() throws {
        let spotify = try #require(NowPlayingService.track(from: [
            "title": "Spotify Track",
            "bundleIdentifier": "opaque.player",
            "parentApplicationBundleIdentifier": "com.spotify.client",
            "playing": true
        ]))
        let appleMusic = try #require(NowPlayingService.track(from: [
            "title": "Apple Music Track",
            "bundleIdentifier": "opaque.player",
            "parentApplicationBundleIdentifier": "com.apple.Music",
            "playing": true
        ]))
        let genericMusicApp = try #require(NowPlayingService.track(from: [
            "title": "Generic Track",
            "bundleIdentifier": "com.amazon.music",
            "playing": true
        ]))

        #expect(spotify.sourceName == "Spotify")
        #expect(appleMusic.sourceName == "Apple Music")
        #expect(genericMusicApp.sourceName == "미디어 제어")
        #expect(MediaSourceIconResolver.preferredBundleIdentifiers(
            sourceName: spotify.sourceName,
            bundleIdentifier: spotify.bundleIdentifier,
            parentBundleIdentifier: spotify.parentBundleIdentifier
        ).first == "com.spotify.client")
        #expect(MediaSourceIconResolver.preferredBundleIdentifiers(
            sourceName: appleMusic.sourceName,
            bundleIdentifier: appleMusic.bundleIdentifier,
            parentBundleIdentifier: appleMusic.parentBundleIdentifier
        ).first == "com.apple.Music")
        #expect(MediaSourceIconResolver.icon(for: genericMusicApp) != nil)
    }

    @Test func testChromePWAAndParentUseOneLogicalMediaIdentity() throws {
        let pwa = try #require(NowPlayingService.track(from: [
            "title": "Same Song",
            "artist": "Artist",
            "contentItemIdentifier": "item-42",
            "bundleIdentifier": "com.google.Chrome.app.cinhimbnkkaeohfgghhklpknlkffjgod"
        ]))
        let browserParent = try #require(NowPlayingService.track(
            from: [
                "title": "Same Song",
                "artist": "Artist",
                "contentItemIdentifier": "item-42",
                "bundleIdentifier": "com.google.Chrome"
            ],
            reusingArtworkFrom: pwa
        ))

        #expect(pwa.logicalIdentifier == browserParent.logicalIdentifier)
        #expect(browserParent.sourceName == "YouTube Music")
        #expect(MediaSourceIconResolver.preferredBundleIdentifiers(
            sourceName: browserParent.sourceName,
            bundleIdentifier: browserParent.bundleIdentifier,
            parentBundleIdentifier: browserParent.parentBundleIdentifier
        ).first == MediaSourceIconResolver.youTubeMusicBundleIdentifier)
        #expect(MediaSourceIconResolver.icon(for: browserParent) != nil)
    }

    @Test func testParsesStableIdentityAcrossPlaybackStateChanges() throws {
        let playing = try #require(NowPlayingService.track(from: [
            "title": "Track",
            "artist": "Artist",
            "contentItemIdentifier": "content-123",
            "playing": true,
            "elapsedTimeMicros": 1_000_000
        ]))
        let paused = try #require(NowPlayingService.track(from: [
            "title": "Track",
            "artist": "Artist",
            "contentItemIdentifier": "content-123",
            "playing": false,
            "elapsedTimeMicros": 12_000_000
        ]))

        #expect(playing.transitionIdentifier == paused.transitionIdentifier)
        #expect(playing.transitionIdentifier.contains("\u{1E}content-123\u{1E}Track\u{1D}"))
    }

    @Test func testDominantArtworkAccentFollowsArtworkColour() throws {
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 20,
            pixelsHigh: 20,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )
        let representation = try #require(bitmap)
        let blue = NSColor(calibratedRed: 0.12, green: 0.36, blue: 0.92, alpha: 1)
        for y in 0..<20 {
            for x in 0..<20 {
                representation.setColor(blue, atX: x, y: y)
            }
        }
        let png = try #require(representation.representation(using: .png, properties: [:]))
        let accent = try #require(MediaAccent.dominant(from: png))
        let artworkTrack = try #require(NowPlayingService.track(from: [
            "title": "Artwork Track",
            "artworkData": png.base64EncodedString()
        ]))
        let missingArtwork = try #require(NowPlayingService.track(from: [
            "title": "Next Track"
        ]))

        #expect(accent.blue > accent.red)
        #expect(accent.blue > accent.green)
        #expect(!ArtworkPresentationPolicy.shouldReplace(
            current: artworkTrack,
            with: missingArtwork
        ))

        var cache = MediaArtworkMemoryCache(capacity: 8)
        _ = cache.resolve(artworkTrack)
        let sameTrackWithoutArtwork = try #require(NowPlayingService.track(from: [
            "title": "Artwork Track"
        ]))
        let recovered = cache.resolve(sameTrackWithoutArtwork)
        #expect(recovered.artworkIdentifier == artworkTrack.artworkIdentifier)
        #expect(recovered.artwork != nil)
        #expect(!recovered.artworkIsInherited)

        let albumArtworkTrack = try #require(NowPlayingService.track(from: [
            "title": "Album Track One",
            "artist": "Album Artist",
            "album": "Shared Album",
            "contentItemIdentifier": "album-one",
            "artworkData": png.base64EncodedString()
        ]))
        _ = cache.resolve(albumArtworkTrack)
        let albumSibling = try #require(NowPlayingService.track(from: [
            "title": "Album Track Two",
            "artist": "Album Artist",
            "album": "Shared Album",
            "contentItemIdentifier": "album-two"
        ]))
        #expect(cache.resolve(albumSibling).artwork != nil)
    }

    @Test func testMergesDiffWithoutReemittingArtwork() {
        let current: [String: Any] = [
            "title": "Track",
            "playing": true,
            "artworkData": "YWJj"
        ]
        let envelope = NowPlayingService.StreamEnvelope(
            isDiff: true,
            payload: ["playing": false, "album": NSNull()]
        )
        let merged = NowPlayingService.applying(envelope, to: current)

        #expect(merged["title"] as? String == "Track")
        #expect(merged["artworkData"] as? String == "YWJj")
        #expect(merged["playing"] as? Bool == false)
        #expect(merged["album"] == nil)
    }

    @Test func testDelayedMetadataKeepsOneLogicalItemIdentity() throws {
        let titleOnly = try #require(NowPlayingService.track(from: [
            "title": "Next Song",
            "artist": "Previous Artist",
            "contentItemIdentifier": "next-item",
            "playing": true
        ]))
        let corrected = try #require(NowPlayingService.track(from: [
            "title": "Next Song",
            "artist": "Next Artist",
            "album": "Next Album",
            "contentItemIdentifier": "next-item",
            "playing": true
        ]))

        #expect(titleOnly.logicalIdentifier == corrected.logicalIdentifier)
        #expect(titleOnly.transitionIdentifier != corrected.transitionIdentifier)
    }

    @Test func testReusedContentIdentifierStillChangesAtTitleBoundary() throws {
        let first = try #require(NowPlayingService.track(from: [
            "title": "First Song",
            "artist": "Artist",
            "contentItemIdentifier": "queue-wide-id"
        ]))
        let second = try #require(NowPlayingService.track(from: [
            "title": "Second Song",
            "artist": "Artist",
            "contentItemIdentifier": "queue-wide-id"
        ]))

        #expect(first.logicalIdentifier != second.logicalIdentifier)
    }

    @Test func testInheritedArtworkIsRemovedAtBoundedCommit() throws {
        let old = try #require(NowPlayingService.track(from: [
            "title": "Old Song",
            "contentItemIdentifier": "old",
            "artworkData": "YWJj"
        ]))
        let inherited = try #require(NowPlayingService.track(
            from: [
                "title": "New Song",
                "contentItemIdentifier": "new"
            ],
            reusingArtworkFrom: old
        ))
        #expect(inherited.artworkIsInherited)

        let stripped = inherited.discardingInheritedArtwork()
        #expect(!stripped.artworkIsInherited)
        #expect(stripped.artworkIdentifier == nil)
        #expect(stripped.artworkData == nil)
    }

    @Test func testPresentationCoordinatorPublishesOnlySettledSnapshot() async throws {
        let old = try #require(NowPlayingService.track(from: [
            "title": "Old Song",
            "artist": "Old Artist",
            "contentItemIdentifier": "old-item",
            "artworkData": "YWJj",
            "playing": true
        ]))
        let titleFragment = try #require(NowPlayingService.track(from: [
            "title": "New Song",
            "artist": "Old Artist",
            "contentItemIdentifier": "new-item",
            "artworkData": "YWJj",
            "playing": true
        ]))
        let artistFragment = try #require(NowPlayingService.track(from: [
            "title": "New Song",
            "artist": "New Artist",
            "contentItemIdentifier": "new-item",
            "artworkData": "YWJj",
            "playing": true
        ]))
        let complete = try #require(NowPlayingService.track(from: [
            "title": "New Song",
            "artist": "New Artist",
            "album": "New Album",
            "contentItemIdentifier": "new-item",
            "artworkData": "ZGVm",
            "playing": true
        ]))

        let coordinator = MediaPresentationCoordinator(
            quietInterval: 0.035,
            maximumInterval: 0.12
        )
        var commits: [NowPlayingTrack] = []

        coordinator.reset(to: old)
        coordinator.onCommit = { track in
            if let track { commits.append(track) }
        }
        coordinator.receive(titleFragment)
        try await Task.sleep(for: .seconds(0.012))
        coordinator.receive(artistFragment)
        try await Task.sleep(for: .seconds(0.012))
        coordinator.receive(complete)
        try await Task.sleep(for: .seconds(0.156))
        #expect(commits.count == 1)
        #expect(commits.first?.transitionIdentifier == complete.transitionIdentifier)
    }

    @Test func testPresentationCoordinatorCancelsPendingWhenReturningToCurrentTrack() async throws {
        let current = try #require(NowPlayingService.track(from: [
            "title": "Current",
            "contentItemIdentifier": "current"
        ]))
        let next = try #require(NowPlayingService.track(from: [
            "title": "Next",
            "contentItemIdentifier": "next"
        ]))
        let coordinator = MediaPresentationCoordinator(
            quietInterval: 0.03,
            maximumInterval: 0.08
        )
        var revisions: [String] = []

        coordinator.reset(to: current)
        coordinator.onCommit = { track in
            if let track { revisions.append(track.transitionIdentifier) }
        }
        coordinator.receive(next)
        coordinator.receive(current)
        try await Task.sleep(for: .seconds(0.12))
        #expect(revisions.last == current.transitionIdentifier)
        #expect(!revisions.contains(next.transitionIdentifier))
    }

    @Test func testPresentationCoordinatorIgnoresTransientEmptySession() async throws {
        let current = try #require(NowPlayingService.track(from: [
            "title": "Current",
            "contentItemIdentifier": "current"
        ]))
        let coordinator = MediaPresentationCoordinator(
            quietInterval: 0.02,
            maximumInterval: 0.05,
            absenceInterval: 0.08
        )
        var committedTitles: [String?] = []

        coordinator.reset(to: current)
        coordinator.onCommit = { committedTitles.append($0?.title) }
        coordinator.receive(nil)
        try await Task.sleep(for: .seconds(0.03))
        coordinator.receive(current)
        try await Task.sleep(for: .seconds(0.09))
        #expect(!committedTitles.contains(where: { $0 == nil }))
        #expect(coordinator.committedTrack?.logicalIdentifier == current.logicalIdentifier)
    }

    @Test func testPresentationCoordinatorEventuallyClearsPersistentSession() async throws {
        let current = try #require(NowPlayingService.track(from: [
            "title": "Current",
            "contentItemIdentifier": "current"
        ]))
        let coordinator = MediaPresentationCoordinator(
            quietInterval: 0.02,
            maximumInterval: 0.05,
            absenceInterval: 0.07
        )
        var cleared = false

        coordinator.reset(to: current)
        coordinator.onCommit = { track in
            if track == nil { cleared = true }
        }
        coordinator.receive(nil)
        coordinator.receive(nil)
        #expect(await eventually { cleared })
        #expect(coordinator.committedTrack == nil)
    }

    @Test func testPresentationCoordinatorDoesNotWaitForDelayedArtwork() async throws {
        let old = try #require(NowPlayingService.track(from: [
            "title": "Old",
            "contentItemIdentifier": "old",
            "artworkData": "YWJj"
        ]))
        let nextWithoutOwnArtwork = try #require(NowPlayingService.track(
            from: [
                "title": "Next",
                "contentItemIdentifier": "next"
            ],
            reusingArtworkFrom: old
        ))
        #expect(nextWithoutOwnArtwork.artworkIsInherited)

        let coordinator = MediaPresentationCoordinator(
            quietInterval: 0.02,
            maximumInterval: 0.20,
            absenceInterval: 0.08
        )
        var committed = false
        let startedAt = Date()
        var elapsed: TimeInterval?

        coordinator.reset(to: old)
        coordinator.onCommit = { track in
            guard track?.logicalIdentifier == nextWithoutOwnArtwork.logicalIdentifier else { return }
            elapsed = Date().timeIntervalSince(startedAt)
            committed = true
        }
        coordinator.receive(nextWithoutOwnArtwork)
        #expect(await eventually { committed })
        #expect(elapsed ?? 1 < 0.12)
    }

    @Test func testPresentationCoordinatorRapidChangesCommitLatestOnly() async throws {
        let tracks = try ["A", "B", "C"].map { title in
            try #require(NowPlayingService.track(from: [
                "title": title,
                "contentItemIdentifier": title.lowercased()
            ]))
        }
        let coordinator = MediaPresentationCoordinator(
            quietInterval: 0.035,
            maximumInterval: 0.12,
            absenceInterval: 0.08
        )
        var committed: [String] = []

        coordinator.reset(to: tracks[0])
        coordinator.onCommit = { track in
            if let track { committed.append(track.title) }
        }
        coordinator.receive(tracks[1])
        try await Task.sleep(for: .seconds(0.012))
        coordinator.receive(tracks[2])
        try await Task.sleep(for: .seconds(0.098))
        #expect(committed == ["C"])
    }
}

@Suite struct MediaClassificationAndOrnamentTests {
    @Test func testSeparatesMusicFromPodcastsAndVideos() throws {
        let spotifySong = try #require(NowPlayingService.track(from: [
            "title": "Song",
            "artist": "Artist",
            "bundleIdentifier": "com.spotify.client",
            "isMusicApp": true,
            "mediaType": "Music",
            "playing": true
        ]))
        #expect(spotifySong.contentKind == .music)
        #expect(spotifySong.showsCompactMusicOrnament())

        let spotifyPodcast = try #require(NowPlayingService.track(from: [
            "title": "Podcast Episode",
            "artist": "Host",
            "bundleIdentifier": "com.spotify.client",
            "isMusicApp": true,
            "supportsFastForward15Seconds": true,
            "playing": true
        ]))
        #expect(spotifyPodcast.contentKind == .spokenAudio)
        #expect(!spotifyPodcast.showsCompactMusicOrnament())

        let youtubeVideo = try #require(NowPlayingService.track(from: [
            "title": "Lecture 1",
            "artist": "Channel",
            "bundleIdentifier": "com.google.Chrome",
            "mediaType": "Video",
            "playing": true
        ]))
        #expect(youtubeVideo.contentKind == .video)
        #expect(!youtubeVideo.showsCompactMusicOrnament())
    }

    @Test func testMusicToNonMusicClearsCompactTrackWhileKeepingExpandedControl() throws {
        let service = NowPlayingService(resources: nil, autoStart: false)
        let song = try #require(NowPlayingService.track(from: [
            "title": "Song",
            "contentItemIdentifier": "song-1",
            "bundleIdentifier": "com.spotify.client",
            "mediaType": "Music",
            "artworkData": "YWJj",
            "playing": true
        ]))
        let podcast = try #require(NowPlayingService.track(
            from: [
                "title": "Podcast",
                "contentItemIdentifier": "pod-1",
                "bundleIdentifier": "com.spotify.client",
                "mediaType": "Podcast",
                "playing": true
            ],
            reusingArtworkFrom: song
        ))

        #expect(podcast.artworkData == nil)
        service.applySnapshotForTesting(song)
        #expect(service.compactTrack != nil)
        #expect(service.showsCompactMusicOrnament)

        service.applySnapshotForTesting(podcast)
        #expect(service.track?.title == "Podcast")
        #expect(service.compactTrack == nil)
        #expect(!service.showsCompactMusicOrnament)
    }
}

@Suite struct TimerServiceTests {
    @Test func testLaunchUsesFiveMinutesInsteadOfRestoringAnIdleFiveSecondDraft() throws {
        let suiteName = "com.notchda.xctest.timer-default.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let original = TimerService(defaults: defaults, persistenceKey: "timer", soundEffectRunner: {}, observeWorkspaceWake: false)
        #expect(original.formattedDialReadout == "05:00")
        original.applyConfiguredDuration(5)

        let restored = TimerService(defaults: defaults, persistenceKey: "timer", soundEffectRunner: {}, observeWorkspaceWake: false)
        #expect(restored.phase == .idle)
        #expect(restored.totalDuration == 300)
        #expect(restored.remainingSeconds == 300)
        #expect(restored.timeInputText == "05:00")
    }

    @Test func testRelaunchPreservesARealFiveSecondCountdownAndPausedTimer() throws {
        let suiteName = "com.notchda.xctest.timer-resume.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func makeTimer() -> TimerService {
            TimerService(
                defaults: defaults,
                persistenceKey: "timer",
                nowProvider: { now },
                uptimeProvider: { 10_000 },
                soundEffectRunner: {},
                observeWorkspaceWake: false
            )
        }

        let original = makeTimer()
        original.start(duration: 5)
        let running = makeTimer()
        #expect(running.phase == .running)
        #expect(running.remainingSeconds == 5)
        original.pause()
        let paused = makeTimer()
        #expect(paused.phase == .paused)
        #expect(paused.remainingSeconds == 5)
        original.cancel()
        running.cancel()
        paused.cancel()
    }

    @Test func testFinalTenSecondsAndWakeCompletion() throws {
        let suiteName = "com.notchda.xctest.timer.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var now = Date(timeIntervalSince1970: 1_700_000_000)
        var uptime: TimeInterval = 5_000
        var soundFires = 0

        let timer = TimerService(
            defaults: defaults,
            persistenceKey: "timer.test",
            nowProvider: { now },
            uptimeProvider: { uptime },
            soundEffectRunner: { soundFires += 1 },
            observeWorkspaceWake: false
        )

        timer.start(duration: 12)
        #expect(!timer.isInFinalTenSeconds)

        now.addTimeInterval(2.5)
        uptime += 2.5
        timer.tick()
        #expect(timer.displayCeilingSeconds == 10)
        #expect(timer.isInFinalTenSeconds)

        timer.pause()
        #expect(!timer.isInFinalTenSeconds)

        timer.resume()
        now.addTimeInterval(15)
        uptime += 0.1
        timer.handleSystemWake()
        #expect(timer.phase == .completed)
        #expect(soundFires == 1)
    }

    @Test func testCircularDialBoundaryClampingAndInlineTimeInput() throws {
        let suiteName = "com.notchda.xctest.timerdial.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let timer = TimerService(
            defaults: defaults,
            persistenceKey: "timer.dial.test",
            observeWorkspaceWake: false
        )

        // Signed angle delta across 0 / 2π boundary does not jump by ~2π
        let cwDelta = TimerService.signedAngleDeltaRadians(from: 6.20, to: 0.10)
        #expect(cwDelta > 0)
        #expect(cwDelta < 0.3)

        let ccwDelta = TimerService.signedAngleDeltaRadians(from: 0.10, to: 6.20)
        #expect(ccwDelta < 0)
        #expect(ccwDelta > -0.3)

        // Clamping at minimum (5s) and maximum (3600s) prevents wrap-around
        #expect(TimerService.durationAfterDialAngleDelta(
            currentDuration: 20,
            previousAngleRadians: 1.0,
            currentAngleRadians: 0.0
        ) == TimerService.dialMinSeconds)
        #expect(TimerService.durationAfterDialAngleDelta(
            currentDuration: 3580,
            previousAngleRadians: 0.0,
            currentAngleRadians: 1.0
        ) == TimerService.dialMaxSeconds)

        // Inline center time input parsing & commit
        #expect(TimerService.parseTimeInput("05:45") == 345)
        #expect(TimerService.parseTimeInput("10") == 600)
        #expect(TimerService.parseTimeInput("08:75") == nil)
        for input in ["\(Int.max)", "\(Int.max)m", "\(Int.max):00", "\(Int.max):00:00"] {
            #expect(TimerService.parseTimeInput(input) == nil, "\(input)")
        }

        timer.beginTimeTextEditing()
        #expect(timer.isEditingTimeText)
        #expect(timer.isUserInteracting)
        timer.timeInputText = "invalid"
        #expect(!timer.commitTimeTextEditing())
        #expect(timer.timeInputError != nil)
        timer.timeInputText = "03:30"
        #expect(timer.commitTimeTextEditing())
        #expect(!timer.isEditingTimeText)
        #expect(abs(timer.totalDuration - 210) <= 0.5)
    }
}

@Suite struct ControlSurfaceInteractionTests {
    @Test func testDesktopAndFinderFileWindowHaveDifferentCompactMediaContexts() {
        let frame = CGRect(x: 0, y: 0, width: 1728, height: 1117)
        let folder = DesktopWindowSnapshot(ownerPID: 10, layer: 0, bounds: CGRect(x: 100, y: 100, width: 800, height: 600))
        #expect(DesktopContextProbe.isDesktopActive(foregroundPID: 10, foregroundIsFinder: true, ownPID: 30, screenFrame: frame, windows: []))
        #expect(!DesktopContextProbe.isDesktopActive(foregroundPID: 10, foregroundIsFinder: true, ownPID: 30, screenFrame: frame, windows: [folder]))
        let otherScreen = DesktopWindowSnapshot(ownerPID: 20, layer: 0, bounds: CGRect(x: 1800, y: 100, width: 800, height: 600))
        #expect(DesktopContextProbe.isDesktopActive(foregroundPID: 20, foregroundIsFinder: false, ownPID: 30, screenFrame: frame, windows: [otherScreen]))
    }

    @Test func testContinuousInputCoalescesSamplesAndFlushesTheFinalFraction() {
        var time: TimeInterval = 0
        var values: [Double] = []
        let input = ContinuousControlInput(now: { time })
        input.submit(0.371) { values.append($0) }
        time = 0.003
        input.submit(0.372) { values.append($0) }
        time = 0.006
        input.submit(0.374) { values.append($0) }
        #expect(values == [0.371])
        input.finish()
        #expect(values == [0.371, 0.374])
    }

    @Test func testHorizontalSpacesSwipesAndMomentumNeverProduceControlSteps() {
        var scroll = ControlScrollAccumulator()
        #expect(scroll.consume(deltaX: 0, deltaY: 8, isPrecise: true, isMomentum: false) == nil)
        #expect(scroll.consume(deltaX: 100, deltaY: 3, isPrecise: true, isMomentum: false) == nil)
        #expect(scroll.consume(deltaX: 0, deltaY: 5, isPrecise: true, isMomentum: false) == nil)
        #expect(scroll.consume(deltaX: 0, deltaY: 80, isPrecise: true, isMomentum: true) == nil)
        #expect(scroll.consume(deltaX: 0, deltaY: 7, isPrecise: true, isMomentum: false) == nil)
        #expect(scroll.consume(deltaX: 0, deltaY: 5, isPrecise: true, isMomentum: false) == 1)
    }

    @Test func testDragCoordinatesClampToTheControlAndPreserveAxisDirection() {
        let size = CGSize(width: 68, height: 144)
        #expect(ControlSliderAxis.vertical.fraction(at: CGPoint(x: 34, y: -10), in: size) == 1)
        #expect(ControlSliderAxis.vertical.fraction(at: CGPoint(x: 34, y: 150), in: size) == 0)
        #expect(ControlSliderAxis.vertical.fraction(at: CGPoint(x: 34, y: 72), in: size) == 0.5)
        #expect(ControlSliderAxis.horizontal.fraction(at: CGPoint(x: 34, y: 72), in: size) == 0.5)
        #expect(ControlSliderAxis.vertical.fraction(at: .zero, in: .zero) == nil)
    }

    @Test func testPhysicalCameraFootprintIsTransparentInEveryPanelSize() {
        let geometry = NotchGeometry(
            screenFrame: NSRect(x: 0, y: 0, width: 1728, height: 1117),
            hasPhysicalNotch: true,
            physicalNotchWidth: 185,
            physicalNotchHeight: 32
        )
        for width: CGFloat in [185, 255, 460] {
            let bounds = CGRect(x: 0, y: 0, width: width, height: 312)
            let mask = HardwareNotchExclusionMask(geometry: geometry).path(in: bounds)
            #expect(!mask.contains(CGPoint(x: width / 2, y: 12), eoFill: true))
            #expect(mask.contains(CGPoint(x: width / 2, y: 60), eoFill: true))
        }
        #expect(NotchGeometry.fallback.hardwareCutoutRect(in: CGRect(x: 0, y: 0, width: 460, height: 280)) == nil)
    }
}

@Suite struct WeeklyCalendarTests {
    @Test func testWeekBoundsAndMultiDayEventOccurrence() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 9 * 3600)!
        cal.firstWeekday = 2 // Monday

        let dec30 = cal.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 12))!
        let bounds = CalendarService.weekBounds(containing: dec30, calendar: cal)
        #expect(cal.component(.day, from: bounds.start) == 28)
        #expect(cal.component(.month, from: bounds.end) == 1)
        #expect(cal.component(.day, from: bounds.end) == 4)

        let service = CalendarService(calendarProvider: { cal }, nowProvider: { dec30 })
        #expect(service.weekDays.count == 7)
        #expect(service.weekDays.filter { $0.isToday }.count == 1)
        #expect(service.weekDays.filter { $0.isSelected }.count == 1)
    }
}

@Suite struct HardwareAndTabTransitionTests {
    @Test func testContinuousHardwarePolicyPreservesExternalFractions() {
        #expect(abs(HardwareLevelPolicy.clamp(0.374) - 0.374) <= 0.0001)
        #expect(abs(HardwareLevelPolicy.clamp(0.376) - 0.376) <= 0.0001)
        #expect(abs(HardwareLevelPolicy.adjustedValue(from: 0.375, direction: 1) - 0.385) <= 0.0001)
        #expect(abs(HardwareLevelPolicy.adjustedValue(from: 0.375, direction: -1) - 0.365) <= 0.0001)
    }

    @Test func testTopLevelTabsAndShellExpansionContinuityToHome() {
        #expect(IslandExpandedTab.allCases.map(\.rawValue) == ["홈", "미디어", "보관함"])

        let geometry = NotchGeometry(
            screenFrame: NSRect(x: 0, y: 0, width: 1_512, height: 982),
            hasPhysicalNotch: true,
            physicalNotchWidth: 184,
            physicalNotchHeight: 32
        )
        let collapsedSize = geometry.size(for: .collapsed, activity: .none)
        let mediaSize = geometry.size(for: .expanded, activity: .none, activeTab: .media)
        let shelfSize = geometry.size(for: .expanded, activity: .none, activeTab: .shelf)
        let homeSize = geometry.size(for: .expanded, activity: .none, activeTab: .home)

        #expect(abs(IslandRootView.shellExpansion(for: collapsedSize, geometry: geometry, collapsedActivity: .none) - 0.0) <= 0.0001)
        #expect(abs(IslandRootView.shellExpansion(for: mediaSize, geometry: geometry, collapsedActivity: .none) - 1.0) <= 0.0001)
        #expect(abs(IslandRootView.shellExpansion(for: shelfSize, geometry: geometry, collapsedActivity: .none) - 1.0) <= 0.0001)
        #expect(abs(IslandRootView.shellExpansion(for: homeSize, geometry: geometry, collapsedActivity: .none) - 1.0) <= 0.0001)
        // Intermediate height during .media -> .home spring transition must also stay at 1.0
        let midTransitionSize = NSSize(width: mediaSize.width, height: 248)
        #expect(abs(IslandRootView.shellExpansion(for: midTransitionSize, geometry: geometry, collapsedActivity: .none) - 1.0) <= 0.0001)
    }

    @Test func testSelectedDayThreeOrMoreEventsPreservedForScrolling() {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: "ko_KR")
        cal.firstWeekday = 1
        let today = cal.date(from: DateComponents(year: 2026, month: 10, day: 21, hour: 9, minute: 0))!
        let dayStart = cal.startOfDay(for: today)
        let events = [
            CalendarEventItem(
                id: "ev-1",
                title: "오전 스탠드업",
                startDate: dayStart.addingTimeInterval(10 * 3600),
                endDate: dayStart.addingTimeInterval(10.5 * 3600),
                isAllDay: false,
                calendarColor: .systemBlue,
                calendarTitle: "업무"
            ),
            CalendarEventItem(
                id: "ev-2",
                title: "디자인 시스템 리뷰",
                startDate: dayStart.addingTimeInterval(14 * 3600),
                endDate: dayStart.addingTimeInterval(15 * 3600),
                isAllDay: false,
                calendarColor: .systemGreen,
                calendarTitle: "디자인"
            ),
            CalendarEventItem(
                id: "ev-3",
                title: "릴리스 최종 점검",
                startDate: dayStart.addingTimeInterval(18 * 3600),
                endDate: dayStart.addingTimeInterval(19 * 3600),
                isAllDay: false,
                calendarColor: .systemOrange,
                calendarTitle: "릴리스"
            )
        ]
        let service = CalendarService(
            calendarProvider: { cal },
            nowProvider: { today },
            customEventFetcher: { _, _ in
                events
            }
        )
        service.start()
        #expect(service.selectedDateEvents.count == 3)
        #expect(service.selectedDateEvents.map(\.id) == ["ev-1", "ev-2", "ev-3"])
    }
}

@Suite struct PanelSpringTests {
    @Test func testSpringKeepsTopEdgeAndCenterWhileExpanding() {
        // Critically-damped spring preserves velocity across mid-flight reversal
        let collapsed = NSRect(x: 650, y: 948, width: 212, height: 34)
        let expanded = NSRect(x: 526, y: 692, width: 460, height: 290)
        var animator = PanelFrameSpringAnimator(initialFrame: collapsed)
        animator.retarget(to: expanded, targetExpanded: true)
        let mid = animator.step(dt: 0.07)
        #expect(mid.width > collapsed.width)
        #expect(mid.width < expanded.width)
        #expect(abs(mid.maxY - collapsed.maxY) <= 0.01)
        #expect(abs(mid.midX - collapsed.midX) <= 0.01)
        animator.retarget(to: collapsed, targetExpanded: false)
        let reversed = animator.step(dt: 1.0 / 120.0)
        // Preserved outward velocity carries the first reversed step past `mid`
        // instead of snapping back toward the collapsed width.
        #expect(reversed.width >= mid.width)
        #expect(reversed.width < mid.width + 20)
    }

    @Test func testSpringKeepsPositionAndVelocityOnReversal() {
        // Critically-damped spring mid-flight reversal continuity
        let collapsed = NSRect(x: 650, y: 948, width: 212, height: 34)
        let expanded = NSRect(x: 526, y: 692, width: 460, height: 290)
        var spring = PanelFrameSpringAnimator(initialFrame: collapsed)
        spring.retarget(to: expanded, targetExpanded: true)
        let mid = spring.step(dt: 0.05)
        let preVel = spring.widthSpring.velocity
        spring.retarget(to: collapsed, targetExpanded: false)
        #expect(abs(spring.currentFrame.width - mid.width) <= 0.001)
        #expect(abs(spring.widthSpring.velocity - preVel) <= 0.001)
        let next = spring.step(dt: 1.0 / 120.0)
        #expect(next.width > mid.width)
        #expect(spring.widthSpring.velocity < preVel)
    }
}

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
