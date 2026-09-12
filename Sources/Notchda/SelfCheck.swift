import AppKit
import Foundation

enum SelfCheck {
    static func run() -> Int32 {
        var failures: [String] = []

        checkGeometry(failures: &failures)
        checkNowPlayingParsing(failures: &failures)
        checkPresentationStabilization(failures: &failures)
        checkHomeTab(failures: &failures)

        if failures.isEmpty {
            print("SELF-CHECK PASSED")
            return 0
        }

        for failure in failures {
            fputs("SELF-CHECK FAILED: \(failure)\n", stderr)
        }
        return 1
    }

    private static func checkGeometry(failures: inout [String]) {
        let frame = NSRect(x: 0, y: 0, width: 1_512, height: 982)
        let geometry = NotchGeometry.calculate(
            screenFrame: frame,
            safeTop: 34,
            auxiliaryLeft: NSRect(x: 0, y: 948, width: 660, height: 34),
            auxiliaryRight: NSRect(x: 852, y: 948, width: 660, height: 34)
        )
        expect(geometry.hasPhysicalNotch, "physical notch inference", failures: &failures)
        expect(geometry.physicalNotchWidth == 192, "physical notch width", failures: &failures)
        expect(
            geometry.panelFrame(for: .expanded).maxY == frame.maxY,
            "top-anchored panel frame",
            failures: &failures
        )

        let floating = NotchGeometry.calculate(
            screenFrame: frame,
            safeTop: 0,
            auxiliaryLeft: nil,
            auxiliaryRight: nil
        )
        expect(!floating.hasPhysicalNotch, "notchless screen fallback", failures: &failures)
        expect(
            floating.panelFrame(for: .collapsed).maxY == frame.maxY - 8,
            "floating pill top inset",
            failures: &failures
        )

        let sixteenInch = NotchGeometry.calculate(
            screenFrame: NSRect(x: 0, y: 0, width: 1_728, height: 1_117),
            safeTop: 32,
            auxiliaryLeft: nil,
            auxiliaryRight: nil
        )
        expect(sixteenInch.physicalNotchWidth == 185, "16-inch M5 notch fallback width", failures: &failures)
        expect(sixteenInch.size(for: .collapsed).width == 185, "idle notch has no overhang", failures: &failures)
        expect(
            sixteenInch.size(for: .collapsed, mediaActive: true).width == 255,
            "playing media creates left and right overhang",
            failures: &failures
        )
        let idleFrame = sixteenInch.panelFrame(for: .collapsed)
        let playingFrame = sixteenInch.panelFrame(for: .collapsed, mediaActive: true)
        expect(idleFrame.midX == playingFrame.midX, "media wings stay centered", failures: &failures)
        expect(
            idleFrame.minX - playingFrame.minX == playingFrame.maxX - idleFrame.maxX,
            "media wings expand symmetrically",
            failures: &failures
        )
        let fourteenInch = NotchGeometry.calculate(
            screenFrame: NSRect(x: 0, y: 0, width: 1_512, height: 982),
            safeTop: 34,
            auxiliaryLeft: nil,
            auxiliaryRight: nil
        )
        expect(fourteenInch.physicalNotchWidth == 192, "14-inch notch fallback width", failures: &failures)
        expect(fourteenInch.physicalNotchHeight == 34, "14-inch notch fallback height", failures: &failures)

        expect(sixteenInch.contentTopInset(for: .expanded) == 32, "expanded content safe inset", failures: &failures)
    }

    private static func checkNowPlayingParsing(failures: inout [String]) {
        let track = NowPlayingService.track(from: [
            "title": "Test Track",
            "artist": "Test Artist",
            "album": "Test Album",
            "bundleIdentifier": "com.google.Chrome.app.cinhimbnkkaeohfgghhklpknlkffjgod",
            "playing": true,
            "durationMicros": 180_000_000,
            "elapsedTimeMicros": 30_000_000,
            "timestampEpochMicros": 1_000_000,
            "playbackRate": 1
        ])
        expect(track?.title == "Test Track", "Now Playing title parsing", failures: &failures)
        expect(track?.isPlaying == true, "Now Playing playback parsing", failures: &failures)
        expect(track?.duration == 180, "Now Playing duration conversion", failures: &failures)
        expect(track?.sourceName == "YouTube Music", "YouTube Music source recognition", failures: &failures)

        let spotify = NowPlayingService.track(from: [
            "title": "Spotify Track",
            "bundleIdentifier": "opaque.player",
            "parentApplicationBundleIdentifier": "com.spotify.client",
            "playing": true
        ])
        let appleMusic = NowPlayingService.track(from: [
            "title": "Apple Music Track",
            "bundleIdentifier": "opaque.player",
            "parentApplicationBundleIdentifier": "com.apple.Music",
            "playing": true
        ])
        let genericMusic = NowPlayingService.track(from: [
            "title": "Generic Track",
            "bundleIdentifier": "com.amazon.music",
            "playing": true
        ])
        expect(spotify?.sourceName == "Spotify", "Spotify parent source recognition", failures: &failures)
        expect(appleMusic?.sourceName == "Apple Music", "Apple Music source recognition", failures: &failures)
        expect(genericMusic?.sourceName == "미디어 제어", "generic music source fallback", failures: &failures)
        if let spotify {
            expect(
                MediaSourceIconResolver.preferredBundleIdentifiers(
                    sourceName: spotify.sourceName,
                    bundleIdentifier: spotify.bundleIdentifier,
                    parentBundleIdentifier: spotify.parentBundleIdentifier
                ).first == "com.spotify.client",
                "Spotify app icon lookup candidate",
                failures: &failures
            )
        }
        if let appleMusic {
            expect(
                MediaSourceIconResolver.preferredBundleIdentifiers(
                    sourceName: appleMusic.sourceName,
                    bundleIdentifier: appleMusic.bundleIdentifier,
                    parentBundleIdentifier: appleMusic.parentBundleIdentifier
                ).first == "com.apple.Music",
                "Apple Music app icon lookup candidate",
                failures: &failures
            )
        }

        let browserChild = NowPlayingService.track(from: [
            "title": "Same Browser Song",
            "contentItemIdentifier": "browser-item",
            "bundleIdentifier": "com.google.Chrome.app.cinhimbnkkaeohfgghhklpknlkffjgod"
        ])
        let browserParent = browserChild.flatMap { previous in
            NowPlayingService.track(
                from: [
                    "title": "Same Browser Song",
                    "contentItemIdentifier": "browser-item",
                    "bundleIdentifier": "com.google.Chrome"
                ],
                reusingArtworkFrom: previous
            )
        }
        expect(
            browserChild?.logicalIdentifier == browserParent?.logicalIdentifier,
            "browser child and parent share media identity",
            failures: &failures
        )
        expect(
            browserParent?.sourceName == "YouTube Music",
            "browser source classification survives handoff",
            failures: &failures
        )
        if let browserParent {
            expect(
                MediaSourceIconResolver.preferredBundleIdentifiers(
                    sourceName: browserParent.sourceName,
                    bundleIdentifier: browserParent.bundleIdentifier,
                    parentBundleIdentifier: browserParent.parentBundleIdentifier
                ).first == MediaSourceIconResolver.youTubeMusicBundleIdentifier,
                "YouTube Music app icon is preferred over the browser icon",
                failures: &failures
            )
        }

        let refreshedSnapshotData = try? JSONSerialization.data(withJSONObject: [
            "title": "Recovered",
            "contentItemIdentifier": "recovered",
            "playing": true
        ])
        let refreshedSnapshot: NowPlayingTrack?
        if let refreshedSnapshotData {
            do {
                refreshedSnapshot = try NowPlayingService.decodeSnapshotData(refreshedSnapshotData)
            } catch {
                refreshedSnapshot = nil
            }
        } else {
            refreshedSnapshot = nil
        }
        expect(
            refreshedSnapshot?.title == "Recovered",
            "one-shot artwork refresh snapshot parsing",
            failures: &failures
        )

        let identifiedTrack = NowPlayingService.track(from: [
            "title": "Identified Track",
            "contentItemIdentifier": "track-42",
            "playing": true
        ])
        expect(
            identifiedTrack?.transitionIdentifier.contains("\u{1E}track-42\u{1E}Identified Track\u{1D}") == true,
            "stable namespaced media identity",
            failures: &failures
        )

        if let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 12,
            pixelsHigh: 12,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) {
            let blue = NSColor(calibratedRed: 0.10, green: 0.32, blue: 0.94, alpha: 1)
            for y in 0..<12 {
                for x in 0..<12 { bitmap.setColor(blue, atX: x, y: y) }
            }
            let artwork = bitmap.representation(using: .png, properties: [:])
            let colouredTrack = artwork.flatMap { data in
                NowPlayingService.track(from: [
                    "title": "Blue Cover",
                    "artworkData": data.base64EncodedString(),
                    "playing": true
                ])
            }
            expect(
                colouredTrack.map { $0.accent.blue > $0.accent.red && $0.accent.blue > $0.accent.green }
                    == true,
                "album artwork dominant colour",
                failures: &failures
            )
            let missingArtwork = NowPlayingService.track(from: ["title": "Next Without Artwork"])
            expect(
                colouredTrack.flatMap { current in
                    missingArtwork.map {
                        !ArtworkPresentationPolicy.shouldReplace(current: current, with: $0)
                    }
                } == true,
                "complete album artwork survives an empty replacement",
                failures: &failures
            )
            if let colouredTrack, let artwork {
                var cache = MediaArtworkMemoryCache(capacity: 8)
                _ = cache.resolve(colouredTrack)
                let sameTrackWithoutArtwork = NowPlayingService.track(from: [
                    "title": "Blue Cover",
                    "playing": true
                ])
                let recovered = sameTrackWithoutArtwork.map { cache.resolve($0) }
                expect(
                    recovered?.artworkIdentifier == colouredTrack.artworkIdentifier
                        && recovered?.artwork != nil
                        && recovered?.artworkIsInherited == false,
                    "rapid round-trip restores exact cached album artwork",
                    failures: &failures
                )

                let albumTrack = NowPlayingService.track(from: [
                    "title": "Album One",
                    "artist": "Album Artist",
                    "album": "Shared Album",
                    "contentItemIdentifier": "album-one",
                    "artworkData": artwork.base64EncodedString()
                ])
                if let albumTrack {
                    _ = cache.resolve(albumTrack)
                    let sibling = NowPlayingService.track(from: [
                        "title": "Album Two",
                        "artist": "Album Artist",
                        "album": "Shared Album",
                        "contentItemIdentifier": "album-two"
                    ])
                    expect(
                        sibling.map { cache.resolve($0).artwork != nil } == true,
                        "same-album metadata recovers missing cover",
                        failures: &failures
                    )
                } else {
                    failures.append("same-album artwork cache setup")
                }
            } else {
                failures.append("artwork cache setup")
            }
        } else {
            failures.append("album artwork dominant colour setup")
        }

        let merged = NowPlayingService.applying(
            .init(isDiff: true, payload: ["playing": false, "album": NSNull()]),
            to: ["title": "Test Track", "playing": true, "album": "Test Album"]
        )
        expect(merged["title"] as? String == "Test Track", "Now Playing diff merge", failures: &failures)
        expect(merged["album"] == nil, "Now Playing diff null removal", failures: &failures)

        let reusedFirst = NowPlayingService.track(from: [
            "title": "First",
            "contentItemIdentifier": "queue-id"
        ])
        let reusedSecond = NowPlayingService.track(from: [
            "title": "Second",
            "contentItemIdentifier": "queue-id"
        ])
        expect(
            reusedFirst?.logicalIdentifier != reusedSecond?.logicalIdentifier,
            "reused content ID respects title boundary",
            failures: &failures
        )

        if let oldArtwork = NowPlayingService.track(from: [
            "title": "Old",
            "contentItemIdentifier": "old-art",
            "artworkData": "YWJj"
        ]),
        let inheritedArtwork = NowPlayingService.track(
            from: [
                "title": "New",
                "contentItemIdentifier": "new-art"
            ],
            reusingArtworkFrom: oldArtwork
        ) {
            let stripped = inheritedArtwork.discardingInheritedArtwork()
            expect(inheritedArtwork.artworkIsInherited, "inherited artwork provenance", failures: &failures)
            expect(stripped.artworkData == nil, "stale artwork bounded removal", failures: &failures)
        } else {
            failures.append("inherited artwork setup")
        }
    }

    private static func checkPresentationStabilization(failures: inout [String]) {
        guard let old = NowPlayingService.track(from: [
            "title": "Old",
            "artist": "Old Artist",
            "contentItemIdentifier": "old",
            "artworkData": "YWJj",
            "playing": true
        ]),
        let titleFragment = NowPlayingService.track(from: [
            "title": "New",
            "artist": "Old Artist",
            "contentItemIdentifier": "new",
            "artworkData": "YWJj",
            "playing": true
        ]),
        let artistFragment = NowPlayingService.track(from: [
            "title": "New",
            "artist": "New Artist",
            "contentItemIdentifier": "new",
            "artworkData": "YWJj",
            "playing": true
        ]),
        let complete = NowPlayingService.track(from: [
            "title": "New",
            "artist": "New Artist",
            "contentItemIdentifier": "new",
            "artworkData": "ZGVm",
            "playing": true
        ])
        else {
            failures.append("presentation stabilization setup")
            return
        }

        let coordinator = MediaPresentationCoordinator(
            quietInterval: 0.02,
            maximumInterval: 0.08
        )
        coordinator.reset(to: old)
        var revisions: [String] = []
        coordinator.onCommit = { track in
            if let track { revisions.append(track.transitionIdentifier) }
        }
        coordinator.receive(titleFragment)
        coordinator.receive(artistFragment)
        coordinator.receive(complete)

        let deadline = Date().addingTimeInterval(0.12)
        while Date() < deadline {
            _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.005))
        }
        expect(
            revisions == [complete.transitionIdentifier],
            "fragmented media metadata commits once",
            failures: &failures
        )

        let returnCoordinator = MediaPresentationCoordinator(
            quietInterval: 0.02,
            maximumInterval: 0.08
        )
        returnCoordinator.reset(to: old)
        var returnedRevisions: [String] = []
        returnCoordinator.onCommit = { track in
            if let track { returnedRevisions.append(track.transitionIdentifier) }
        }
        returnCoordinator.receive(titleFragment)
        returnCoordinator.receive(old)
        let returnDeadline = Date().addingTimeInterval(0.12)
        while Date() < returnDeadline {
            _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.005))
        }
        expect(
            returnedRevisions.last == old.transitionIdentifier
                && !returnedRevisions.contains(titleFragment.transitionIdentifier),
            "next then previous cancels pending presentation",
            failures: &failures
        )

        if let delayedArtwork = NowPlayingService.track(
            from: [
                "title": "Delayed Artwork",
                "contentItemIdentifier": "delayed-artwork",
                "playing": true
            ],
            reusingArtworkFrom: old
        ) {
            let fastCoordinator = MediaPresentationCoordinator(
                quietInterval: 0.015,
                maximumInterval: 0.12,
                absenceInterval: 0.06
            )
            fastCoordinator.reset(to: old)
            var fastCommit: NowPlayingTrack?
            fastCoordinator.onCommit = { fastCommit = $0 }
            fastCoordinator.receive(delayedArtwork)
            let fastDeadline = Date().addingTimeInterval(0.045)
            while Date() < fastDeadline {
                _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.003))
            }
            expect(
                fastCommit?.logicalIdentifier == delayedArtwork.logicalIdentifier,
                "metadata does not wait for delayed artwork",
                failures: &failures
            )
        } else {
            failures.append("delayed artwork presentation setup")
        }

        if let rapidMiddle = NowPlayingService.track(from: [
            "title": "Rapid Middle",
            "contentItemIdentifier": "rapid-middle"
        ]),
        let rapidLatest = NowPlayingService.track(from: [
            "title": "Rapid Latest",
            "contentItemIdentifier": "rapid-latest"
        ]) {
            let rapidCoordinator = MediaPresentationCoordinator(
                quietInterval: 0.02,
                maximumInterval: 0.08,
                absenceInterval: 0.06
            )
            rapidCoordinator.reset(to: old)
            var rapidTitles: [String] = []
            rapidCoordinator.onCommit = { track in
                if let track { rapidTitles.append(track.title) }
            }
            rapidCoordinator.receive(rapidMiddle)
            rapidCoordinator.receive(rapidLatest)
            let rapidDeadline = Date().addingTimeInterval(0.07)
            while Date() < rapidDeadline {
                _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.003))
            }
            expect(
                rapidTitles == [rapidLatest.title],
                "rapid media changes commit latest track only",
                failures: &failures
            )
        } else {
            failures.append("rapid media transition setup")
        }

        let absenceCoordinator = MediaPresentationCoordinator(
            quietInterval: 0.01,
            maximumInterval: 0.03,
            absenceInterval: 0.06
        )
        absenceCoordinator.reset(to: old)
        var absenceCommitted = false
        absenceCoordinator.onCommit = { track in
            if track == nil { absenceCommitted = true }
        }
        absenceCoordinator.receive(nil)
        let recoveryDeadline = Date().addingTimeInterval(0.02)
        while Date() < recoveryDeadline {
            _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.003))
        }
        absenceCoordinator.receive(old)
        let settledRecoveryDeadline = Date().addingTimeInterval(0.08)
        while Date() < settledRecoveryDeadline {
            _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.003))
        }
        expect(
            !absenceCommitted && absenceCoordinator.committedTrack?.logicalIdentifier == old.logicalIdentifier,
            "transient empty media session does not clear pixels",
            failures: &failures
        )
    }

    private static func checkHomeTab(failures: inout [String]) {
        let weather = WeatherSnapshot(
            temperature: 22,
            conditionSymbol: "sun.max.fill",
            conditionText: "맑음",
            highTemperature: 25,
            lowTemperature: 15,
            locationName: "서울",
            conditionTint: .orange
        )
        expect(weather.temperature == 22, "weather temperature", failures: &failures)
        expect(weather.conditionSymbol == "sun.max.fill", "weather symbol", failures: &failures)

        let allDayEvent = CalendarEventItem(
            id: "test-all-day",
            title: "종일 일정",
            startDate: Date(),
            endDate: Date(),
            isAllDay: true,
            calendarColor: .systemBlue,
            calendarTitle: "캘린더",
            location: "서울"
        )
        expect(allDayEvent.formattedTime == "종일", "all-day calendar time formatting", failures: &failures)

        let tabHome = IslandExpandedTab.home
        let tabMedia = IslandExpandedTab.media
        let tabShelf = IslandExpandedTab.shelf
        expect(tabHome.rawValue == "홈", "tab home raw value", failures: &failures)
        expect(tabMedia.rawValue == "미디어", "tab media raw value", failures: &failures)
        expect(tabShelf.rawValue == "보관함", "tab shelf raw value", failures: &failures)

        let shelfService = ShelfService()
        let tempURL = URL(fileURLWithPath: "/System/Applications/Calendar.app")
        shelfService.addURLs([tempURL])
        expect(shelfService.items.contains(where: { $0.url == tempURL }), "shelf add URL", failures: &failures)
        if let item = shelfService.items.first(where: { $0.url == tempURL }) {
            expect(item.name == "Calendar.app", "shelf item name", failures: &failures)
            shelfService.removeItem(id: item.id)
            expect(!shelfService.items.contains(where: { $0.url == tempURL }), "shelf remove item", failures: &failures)
        }
    }

    private static func expect(
        _ condition: @autoclosure () -> Bool,
        _ message: String,
        failures: inout [String]
    ) {
        if !condition() { failures.append(message) }
    }
}
