import AppKit
import CryptoKit
import Foundation

enum SelfCheck {
    static func run() -> Int32 {
        var failures: [String] = []

        checkGeometry(failures: &failures)
        checkNowPlayingParsing(failures: &failures)
        checkMediaClassificationAndCollapsedPolicy(failures: &failures)
        checkPresentationStabilization(failures: &failures)
        checkHomeTabAndWeeklyCalendar(failures: &failures)
        checkTimerAndCircularDial(failures: &failures)
        checkControlSurfaceInteraction(failures: &failures)
        checkDesktopContext(failures: &failures)
        checkStationaryPanelSpace(failures: &failures)
        checkWaveformMotion(failures: &failures)
        checkQuickSettingsAndAudioOutput(failures: &failures)
        checkClipboardHistoryAndEncryption(failures: &failures)
        checkTabTransitionAndCalendarScroll(failures: &failures)
        checkShaderAndTopNotchBlackout(failures: &failures)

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
        let expandedBounds = CGRect(origin: .zero, size: sixteenInch.size(for: .expanded))
        let hardwareMask = HardwareNotchExclusionMask(geometry: sixteenInch).path(in: expandedBounds)
        expect(
            !hardwareMask.contains(CGPoint(x: expandedBounds.midX, y: 12), eoFill: true),
            "physical camera region is excluded from window snapshots",
            failures: &failures
        )
        expect(
            hardwareMask.contains(CGPoint(x: expandedBounds.midX, y: 50), eoFill: true),
            "expanded content below the camera stays visible",
            failures: &failures
        )
        expect(floating.hardwareCutoutRect(in: expandedBounds) == nil, "external display has no camera hole", failures: &failures)
        expect(
            sixteenInch.size(for: .expanded, activeTab: .home).height == 32 + 280,
            "expanded home tab height",
            failures: &failures
        )
        expect(
            sixteenInch.size(for: .expanded, activeTab: .media).height == 32 + 190,
            "expanded media tab tailored compact height",
            failures: &failures
        )
        expect(
            sixteenInch.size(for: .expanded, activeTab: .shelf).height == 32 + 236,
            "expanded shelf tab height",
            failures: &failures
        )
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

    private static func checkHomeTabAndWeeklyCalendar(failures: inout [String]) {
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

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 9 * 3600)!
        cal.firstWeekday = 2 // Monday start

        // Year boundary week: 2026-12-30 (Wed) -> week should run 2026-12-28 (Mon) to 2027-01-04 (Mon)
        let refComps = DateComponents(year: 2026, month: 12, day: 30, hour: 14, minute: 0)
        let refDate = cal.date(from: refComps)!
        let bounds = CalendarService.weekBounds(containing: refDate, calendar: cal)
        expect(
            cal.component(.year, from: bounds.start) == 2026
                && cal.component(.month, from: bounds.start) == 12
                && cal.component(.day, from: bounds.start) == 28,
            "weekly calendar respects Monday firstWeekday across year boundary start",
            failures: &failures
        )
        expect(
            cal.component(.year, from: bounds.end) == 2027
                && cal.component(.month, from: bounds.end) == 1
                && cal.component(.day, from: bounds.end) == 4,
            "weekly calendar spans across year boundary to Jan 4",
            failures: &failures
        )

        // All-day and multi-day event occurrence across days
        let day1 = cal.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 0, minute: 0))!
        let day2 = cal.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 0, minute: 0))!
        let day3 = cal.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 0, minute: 0))!
        let multiDayEvent = CalendarEventItem(
            id: "multi-day",
            title: "연말 워크숍",
            startDate: cal.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 10, minute: 0))!,
            endDate: cal.date(from: DateComponents(year: 2026, month: 12, day: 30, hour: 18, minute: 0))!,
            isAllDay: false,
            calendarColor: .systemBlue,
            calendarTitle: "업무",
            location: "서울"
        )
        expect(multiDayEvent.occurs(on: day1, calendar: cal), "multi-day event occurs on day 1", failures: &failures)
        expect(multiDayEvent.occurs(on: day2, calendar: cal), "multi-day event occurs on day 2", failures: &failures)
        expect(!multiDayEvent.occurs(on: day3, calendar: cal), "multi-day event does not occur on day 3", failures: &failures)

        let allDayEvent = CalendarEventItem(
            id: "test-all-day",
            title: "종일 일정",
            startDate: day1,
            endDate: cal.date(byAdding: .day, value: 1, to: day1)!,
            isAllDay: true,
            calendarColor: .systemBlue,
            calendarTitle: "캘린더",
            location: "서울"
        )
        expect(allDayEvent.formattedTime == "종일", "all-day calendar time formatting", failures: &failures)
        expect(allDayEvent.occurs(on: day1, calendar: cal), "all-day event occurs on its day", failures: &failures)
        expect(!allDayEvent.occurs(on: day2, calendar: cal), "single all-day event does not bleed into next day", failures: &failures)

        // CalendarService week strip & navigation even without EventKit prompt
        let calendarService = CalendarService(
            calendarProvider: { cal },
            nowProvider: { refDate }
        )
        expect(calendarService.weekDays.count == 7, "weekly calendar builds 7 horizontal days", failures: &failures)
        expect(
            calendarService.weekDays.filter { $0.isToday }.count == 1
                && calendarService.weekDays.filter { $0.isSelected }.count == 1,
            "weekly calendar marks today and selected date",
            failures: &failures
        )
        calendarService.selectDate(day1)
        expect(
            cal.isDate(calendarService.selectedDate, inSameDayAs: day1),
            "selecting date in week updates selectedDate",
            failures: &failures
        )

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

    private static func checkMediaClassificationAndCollapsedPolicy(failures: inout [String]) {
        // 1. Confirmed music tracks (YouTube Music, Spotify song, Apple Music song)
        let ytmSong = NowPlayingService.track(from: [
            "title": "Song Title",
            "artist": "Song Artist",
            "bundleIdentifier": "com.google.Chrome.app.cinhimbnkkaeohfgghhklpknlkffjgod",
            "playing": true
        ])
        expect(ytmSong?.contentKind == .music, "YouTube Music classified as music", failures: &failures)
        expect(ytmSong?.showsCompactMusicOrnament() == true, "YouTube Music shows compact ornament", failures: &failures)

        let spotifySong = NowPlayingService.track(from: [
            "title": "Spotify Song",
            "artist": "Spotify Artist",
            "bundleIdentifier": "com.spotify.client",
            "isMusicApp": true,
            "mediaType": "kMRMediaRemoteNowPlayingInfoTypeMusic",
            "durationMicros": 210_000_000,
            "trackNumber": 2,
            "playing": true
        ])
        expect(spotifySong?.contentKind == .music, "Spotify song classified as music", failures: &failures)

        // 2. Spotify podcast (isMusicApp = true, but podcast mediaType or +-15s skip / long unnumbered episode)
        let spotifyPodcastByType = NowPlayingService.track(from: [
            "title": "Daily Tech Podcast #104",
            "artist": "Tech Host",
            "bundleIdentifier": "com.spotify.client",
            "isMusicApp": true,
            "mediaType": "Podcast",
            "playing": true
        ])
        expect(
            spotifyPodcastByType?.contentKind == .spokenAudio,
            "Spotify podcast mediaType classified as spokenAudio",
            failures: &failures
        )
        expect(
            spotifyPodcastByType?.showsCompactMusicOrnament() == false,
            "Spotify podcast hides compact ornament",
            failures: &failures
        )

        let spotifyPodcastBySkipControls = NowPlayingService.track(from: [
            "title": "Deep Dive Episode",
            "artist": "Podcast Show",
            "bundleIdentifier": "com.spotify.client",
            "isMusicApp": true,
            "supportsFastForward15Seconds": true,
            "supportsRewind15Seconds": true,
            "playing": true
        ])
        expect(
            spotifyPodcastBySkipControls?.contentKind == .spokenAudio,
            "Spotify episode with 15s skip controls classified as spokenAudio",
            failures: &failures
        )

        // 3. Regular YouTube / web video / lecture in Chrome or Safari
        let chromeVideo = NowPlayingService.track(from: [
            "title": "CS101 Lecture 5 - Operating Systems",
            "artist": "University Channel",
            "bundleIdentifier": "com.google.Chrome",
            "mediaType": "kMRMediaRemoteNowPlayingInfoTypeVideo",
            "playing": true
        ])
        expect(chromeVideo?.contentKind == .video, "Chrome video classified as video", failures: &failures)
        expect(chromeVideo?.showsCompactMusicOrnament() == false, "Chrome video hides compact ornament", failures: &failures)

        let genericChromeAudio = NowPlayingService.track(from: [
            "title": "Random Web Clip",
            "artist": "Channel",
            "bundleIdentifier": "com.google.Chrome",
            "mediaType": "kMRMediaRemoteNowPlayingInfoTypeAudio",
            "playing": true
        ])
        expect(
            genericChromeAudio?.contentKind == .unknown,
            "Generic browser audio without music signal classified conservatively as unknown",
            failures: &failures
        )
        expect(
            genericChromeAudio?.showsCompactMusicOrnament() == false,
            "Unknown browser audio hides compact ornament",
            failures: &failures
        )

        // 4. Same-item diff missing mediaType preserves classification, whereas new item resets it
        if let spotifySong {
            let sameItemDiff = NowPlayingService.track(
                from: [
                    "title": "Spotify Song",
                    "artist": "Spotify Artist",
                    "bundleIdentifier": "com.spotify.client",
                    "elapsedTimeMicros": 40_000_000,
                    "playing": true
                ],
                reusingArtworkFrom: spotifySong
            )
            expect(
                sameItemDiff?.contentKind == .music,
                "same-item diff preserves music classification",
                failures: &failures
            )
        }

        // 5. Music -> non-music transition strips previous music artwork & clears compactTrack immediately
        let musicPayload: [String: Any] = [
            "title": "Music Track",
            "artist": "Singer",
            "contentItemIdentifier": "music-1",
            "bundleIdentifier": "com.spotify.client",
            "mediaType": "Music",
            "artworkData": "YWJj",
            "playing": true
        ]
        let podcastDiffEnvelope = NowPlayingService.StreamEnvelope(
            isDiff: true,
            payload: [
                "title": "Podcast Episode",
                "contentItemIdentifier": "podcast-1",
                "mediaType": "Podcast",
                "playing": true
            ]
        )
        let mergedAcrossBoundary = NowPlayingService.applying(podcastDiffEnvelope, to: musicPayload)
        expect(
            mergedAcrossBoundary["artworkData"] == nil,
            "diff crossing track boundary drops previous item artworkData",
            failures: &failures
        )

        let service = NowPlayingService(resources: nil, autoStart: false)
        if let musicTrack = NowPlayingService.track(from: musicPayload),
           let nonMusicTrack = NowPlayingService.track(
               from: mergedAcrossBoundary,
               reusingArtworkFrom: musicTrack
           ) {
            expect(
                nonMusicTrack.artworkData == nil && nonMusicTrack.contentKind == .spokenAudio,
                "music to non-music transition does not inherit music cover",
                failures: &failures
            )
            service.applySnapshotForTesting(musicTrack)
            expect(
                service.track != nil && service.compactTrack != nil && service.showsCompactMusicOrnament,
                "music track populates both expanded track and compactTrack",
                failures: &failures
            )

            service.applySnapshotForTesting(nonMusicTrack)
            expect(
                service.track?.title == "Podcast Episode"
                    && service.compactTrack == nil
                    && !service.showsCompactMusicOrnament,
                "switching to non-music keeps expanded track controllable but immediately clears compactTrack",
                failures: &failures
            )

            // 6. Per-source override policy (.automatic / .alwaysMusic / .alwaysHidden)
            service.updateSourceOrnamentPolicies([nonMusicTrack.sourcePolicyKey: .alwaysMusic])
            expect(
                service.compactTrack != nil && service.showsCompactMusicOrnament,
                "alwaysMusic override enables compact ornament for source",
                failures: &failures
            )
            service.updateSourceOrnamentPolicies([nonMusicTrack.sourcePolicyKey: .alwaysHidden])
            expect(
                service.compactTrack == nil && !service.showsCompactMusicOrnament,
                "alwaysHidden override immediately hides compact ornament for source",
                failures: &failures
            )
        } else {
            failures.append("music to non-music transition setup")
        }

        // 7. Geometry & hover area removal when ornaments are hidden
        let sixteenInch = NotchGeometry.calculate(
            screenFrame: NSRect(x: 0, y: 0, width: 1_728, height: 1_117),
            safeTop: 32,
            auxiliaryLeft: nil,
            auxiliaryRight: nil
        )
        let widthNoOrnaments = sixteenInch.size(for: .collapsed, activity: .none).width
        let widthMusic = sixteenInch.size(for: .collapsed, activity: .music).width
        let widthTimerNormal = sixteenInch.size(for: .collapsed, activity: .timerNormal).width
        let widthTimerUrgent = sixteenInch.size(for: .collapsed, activity: .timerUrgent).width
        expect(widthNoOrnaments == 185, "non-music / idle has zero wing overhang", failures: &failures)
        expect(widthMusic == 255, "music activity adds 2x35pt wings", failures: &failures)
        expect(widthTimerNormal == 261, "running timer adds 2x38pt wings", failures: &failures)
        expect(widthTimerUrgent == 273, "urgent final-10s timer expands wings to 2x44pt", failures: &failures)
    }

    private static func checkTimerAndCircularDial(failures: inout [String]) {
        let suiteName = "com.notchda.selfcheck.timer.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            failures.append("timer UserDefaults suite creation")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        var simulatedNow = Date(timeIntervalSince1970: 1_700_000_000)
        var simulatedUptime: TimeInterval = 10_000
        var soundFireCount = 0
        let persistenceKey = "test.timer.state"

        let timer = TimerService(
            defaults: defaults,
            persistenceKey: persistenceKey,
            nowProvider: { simulatedNow },
            uptimeProvider: { simulatedUptime },
            soundEffectRunner: { soundFireCount += 1 },
            observeWorkspaceWake: false
        )

        expect(timer.phase == .idle, "timer starts idle", failures: &failures)
        expect(timer.formattedDialReadout == "05:00", "fresh timer defaults to five minutes", failures: &failures)
        timer.applyConfiguredDuration(5)
        let restoredIdle = TimerService(
            defaults: defaults,
            persistenceKey: persistenceKey,
            soundEffectRunner: {},
            observeWorkspaceWake: false
        )
        expect(restoredIdle.formattedDialReadout == "05:00", "idle five-second draft does not become launch default", failures: &failures)
        timer.start(duration: 5)
        timer.pause()
        let restoredPaused = TimerService(
            defaults: defaults,
            persistenceKey: persistenceKey,
            nowProvider: { simulatedNow },
            uptimeProvider: { simulatedUptime },
            soundEffectRunner: {},
            observeWorkspaceWake: false
        )
        expect(restoredPaused.phase == .paused && restoredPaused.remainingSeconds == 5, "real short paused timer survives relaunch", failures: &failures)
        restoredPaused.cancel()
        timer.start(duration: 15)
        expect(timer.phase == .running, "timer enters running state", failures: &failures)
        expect(!timer.isInFinalTenSeconds, "15s remaining is not in final 10s", failures: &failures)
        expect(
            timer.resolvedCollapsedActivity(musicOrnamentEligible: false) == .timerNormal,
            "normal running timer uses timerNormal activity",
            failures: &failures
        )
        expect(
            timer.resolvedCollapsedActivity(musicOrnamentEligible: true) == .musicAndTimer,
            "music + normal running timer uses musicAndTimer activity",
            failures: &failures
        )

        // Advance to 9.4 seconds left -> ceiling is 10s -> final 10s emphasis active!
        simulatedNow.addTimeInterval(5.6)
        simulatedUptime += 5.6
        timer.tick()
        expect(timer.displayCeilingSeconds == 10, "ceiling at 9.4s is 10s", failures: &failures)
        expect(timer.isInFinalTenSeconds, "10s ceiling triggers final 10s emphasis", failures: &failures)
        expect(
            timer.resolvedCollapsedActivity(musicOrnamentEligible: true) == .timerUrgent,
            "final 10s prioritizes timerUrgent activity",
            failures: &failures
        )

        // Pause during final 10s -> urgent pulse must stop
        timer.pause()
        expect(timer.phase == .paused, "timer pauses cleanly", failures: &failures)
        expect(!timer.isInFinalTenSeconds, "paused timer suppresses final-10s pulsing", failures: &failures)

        // Resume and simulate sleep/wake jump past expiration
        timer.resume()
        expect(timer.phase == .running && timer.isInFinalTenSeconds, "resumed timer restores urgent state", failures: &failures)
        simulatedNow.addTimeInterval(12.0) // Wall clock advanced during sleep
        simulatedUptime += 0.2             // Uptime barely moved during sleep
        timer.handleSystemWake()

        expect(timer.phase == .completed, "timer completes after sleep/wake past targetEndDate", failures: &failures)
        expect(timer.remainingSeconds == 0, "completed timer has 0 remaining", failures: &failures)
        expect(soundFireCount == 1, "completion sound fires exactly once", failures: &failures)

        // Subsequent ticks must not re-fire completion sound
        timer.tick()
        expect(soundFireCount == 1, "completion does not re-fire on extra ticks", failures: &failures)

        // Relaunch persistence check: start a 30s timer, advance 10s, re-instantiate TimerService
        timer.start(duration: 30)
        simulatedNow.addTimeInterval(10)
        simulatedUptime += 10
        let restoredTimer = TimerService(
            defaults: defaults,
            persistenceKey: persistenceKey,
            nowProvider: { simulatedNow },
            uptimeProvider: { simulatedUptime },
            soundEffectRunner: { soundFireCount += 1 },
            observeWorkspaceWake: false
        )
        expect(
            restoredTimer.phase == .running && restoredTimer.displayCeilingSeconds == 20,
            "relaunched TimerService restores running countdown from targetEndDate",
            failures: &failures
        )
        restoredTimer.cancel()
        expect(restoredTimer.phase == .idle, "cancelled timer returns to idle", failures: &failures)

        // Circular dial angle delta & 0°/360° boundary clamping tests
        let cwDeltaAcrossZero = TimerService.signedAngleDeltaRadians(from: 6.10, to: 0.15)
        expect(cwDeltaAcrossZero > 0 && cwDeltaAcrossZero < 0.5, "clockwise drag across 0 rad yields positive small delta", failures: &failures)
        let ccwDeltaAcrossZero = TimerService.signedAngleDeltaRadians(from: 0.15, to: 6.10)
        expect(ccwDeltaAcrossZero < 0 && ccwDeltaAcrossZero > -0.5, "counter-clockwise drag across 0 rad yields negative small delta", failures: &failures)

        // Dragging counter-clockwise past minimum clamps at dialMinSeconds (5s) instead of wrapping to 60m
        let clampedMin = TimerService.durationAfterDialAngleDelta(
            currentDuration: 20,
            previousAngleRadians: 1.0,
            currentAngleRadians: 0.0
        )
        expect(clampedMin == TimerService.dialMinSeconds, "counter-clockwise dial drag clamps at minimum without wrapping to 60m", failures: &failures)

        // Dragging clockwise past maximum clamps at dialMaxSeconds (3600s) instead of wrapping to 0
        let clampedMax = TimerService.durationAfterDialAngleDelta(
            currentDuration: 3580,
            previousAngleRadians: 0.0,
            currentAngleRadians: 1.0
        )
        expect(clampedMax == TimerService.dialMaxSeconds, "clockwise dial drag clamps at 60m without wrapping to 0", failures: &failures)

        // Active timer dial drag uses draft duration until release and sets isUserInteracting
        restoredTimer.start(duration: 300)
        restoredTimer.beginDialInteraction(initialAngleRadians: 0)
        expect(restoredTimer.isUserInteracting, "dial interaction sets isUserInteracting", failures: &failures)
        restoredTimer.updateDialInteraction(currentAngleRadians: .pi / 3) // +10 minutes
        expect(restoredTimer.phase == .running && restoredTimer.remainingSeconds == 300, "active timer does not restart mid-drag", failures: &failures)
        restoredTimer.endDialInteraction(commit: true)
        expect(!restoredTimer.isUserInteracting, "ending dial interaction clears isUserInteracting", failures: &failures)
        expect(abs(restoredTimer.remainingSeconds - 900) < 1.0, "releasing dial commits new duration to running timer", failures: &failures)

        // Inline center time input parsing & commit/cancel
        if let secs1 = TimerService.parseTimeInput("07:30") {
            expect(secs1 == 450, "parseTimeInput parses mm:ss", failures: &failures)
        } else {
            failures.append("parseTimeInput 07:30 failed")
        }
        if let secs2 = TimerService.parseTimeInput("12") {
            expect(secs2 == 720, "parseTimeInput parses minutes-only as minutes", failures: &failures)
        } else {
            failures.append("parseTimeInput 12 failed")
        }
        expect(TimerService.parseTimeInput("12:75") == nil, "parseTimeInput rejects seconds >= 60", failures: &failures)
        expect(TimerService.parseTimeInput("0:00") == nil, "parseTimeInput rejects 0:00", failures: &failures)

        restoredTimer.beginTimeTextEditing()
        expect(restoredTimer.isEditingTimeText && restoredTimer.isUserInteracting, "beginTimeTextEditing enters editing mode", failures: &failures)
        restoredTimer.timeInputText = "bad-input"
        expect(!restoredTimer.commitTimeTextEditing(), "invalid time input is rejected on commit", failures: &failures)
        expect(restoredTimer.timeInputError != nil && restoredTimer.isEditingTimeText, "invalid time input keeps editor open with error", failures: &failures)
        restoredTimer.timeInputText = "04:15"
        expect(restoredTimer.commitTimeTextEditing(), "valid time input commits cleanly", failures: &failures)
        expect(!restoredTimer.isEditingTimeText && abs(restoredTimer.remainingSeconds - 255) < 1.0, "committed time updates timer duration", failures: &failures)
        restoredTimer.cancel()
    }

    private static func checkDesktopContext(failures: inout [String]) {
        let frame = CGRect(x: 0, y: 0, width: 1728, height: 1117)
        let browser = DesktopWindowSnapshot(ownerPID: 20, layer: 0, bounds: CGRect(x: 100, y: 100, width: 900, height: 700))
        let finder = DesktopWindowSnapshot(ownerPID: 10, layer: 0, bounds: CGRect(x: 200, y: 100, width: 700, height: 500))
        let island = DesktopWindowSnapshot(ownerPID: 30, layer: 26, bounds: CGRect(x: 700, y: 0, width: 255, height: 32))
        func desktop(_ windows: [DesktopWindowSnapshot], finderActive: Bool = true) -> Bool {
            DesktopContextProbe.isDesktopActive(
                foregroundPID: finderActive ? 10 : 20,
                foregroundIsFinder: finderActive,
                ownPID: 30,
                screenFrame: frame,
                windows: windows
            )
        }
        expect(desktop([island]), "bare desktop does not keep compact media visible", failures: &failures)
        expect(desktop([browser, island]), "desktop-focused Finder is distinguished from background app windows", failures: &failures)
        expect(!desktop([finder, island]), "Finder file window is an application context", failures: &failures)
        expect(!desktop([browser, island], finderActive: false), "app Space restores compact music", failures: &failures)
        let otherScreen = DesktopWindowSnapshot(ownerPID: 20, layer: 0, bounds: CGRect(x: 1800, y: 100, width: 800, height: 600))
        expect(desktop([otherScreen], finderActive: false), "windows on another screen do not fill the notch display", failures: &failures)
        expect(
            DesktopContextProbe.windowServerFrame(for: CGRect(x: 0, y: 1117, width: 1728, height: 1117), primaryTop: 1117).minY == -1117,
            "desktop detection converts vertically arranged screens to WindowServer coordinates",
            failures: &failures
        )
    }

    private static func checkStationaryPanelSpace(failures: inout [String]) {
        var creationCount = 0
        var placements: [CGWindowID] = []
        var destroyed: [UInt64] = []
        var memberships: [UInt64]? = [91]
        let space = StationaryPanelSpace(backend: .init(
            create: { creationCount += 1; return 91 },
            placeWindow: { window, _ in placements.append(window) },
            windowSpaces: { _ in memberships },
            destroy: { destroyed.append($0) }
        ))
        expect(!space.attach(windowNumber: -1) && creationCount == 0, "invalid panel IDs never create a Space", failures: &failures)
        expect(space.attach(windowNumber: 45), "panel belongs exclusively to the independent Space", failures: &failures)
        expect(space.attach(windowNumber: 45) && creationCount == 1, "Space transitions reuse one independent Space", failures: &failures)
        expect(placements == [45, 45], "only the supplied panel is attached", failures: &failures)
        memberships = [91, 7]
        expect(!space.attach(windowNumber: 45), "a remaining desktop copy is reported as a failure", failures: &failures)
        memberships = nil
        expect(!space.attach(windowNumber: 45), "unavailable membership is not reported as success", failures: &failures)
        space.stop()
        space.stop()
        expect(destroyed == [91] && space.identifier == nil, "shutdown destroys the private Space exactly once", failures: &failures)
        expect(!StationaryPanelSpace(backend: nil).attach(windowNumber: 45), "missing private APIs preserve the AppKit fallback", failures: &failures)
    }

    private static func checkWaveformMotion(failures: inout [String]) {
        expect(WaveformMotion.shouldAnimate(playing: true, visible: true, attached: true, reduceMotion: false, sleeping: false, lowPower: false), "visible playing waveform animates", failures: &failures)
        expect(!WaveformMotion.shouldAnimate(playing: false, visible: true, attached: true, reduceMotion: false, sleeping: false, lowPower: false), "paused waveform stops", failures: &failures)
        expect(!WaveformMotion.shouldAnimate(playing: true, visible: false, attached: true, reduceMotion: false, sleeping: false, lowPower: false), "hidden waveform stops", failures: &failures)
        expect(!WaveformMotion.shouldAnimate(playing: true, visible: true, attached: false, reduceMotion: false, sleeping: false, lowPower: false), "detached waveform stops", failures: &failures)
        expect(!WaveformMotion.shouldAnimate(playing: true, visible: true, attached: true, reduceMotion: true, sleeping: false, lowPower: false), "waveform honors reduced motion", failures: &failures)
        expect(!WaveformMotion.shouldAnimate(playing: true, visible: true, attached: true, reduceMotion: false, sleeping: true, lowPower: false), "waveform stops during screen sleep", failures: &failures)
        expect(!WaveformMotion.shouldAnimate(playing: true, visible: true, attached: true, reduceMotion: false, sleeping: false, lowPower: true), "waveform stops in low power mode", failures: &failures)
        for count in 1...8 {
            for bar in 0..<count {
                let fractions = WaveformMotion.fractions(bar: bar, count: count)
                expect(fractions.allSatisfy { $0.isFinite && $0 >= 0.23 && $0 <= 0.97 }, "waveform heights stay bounded", failures: &failures)
                expect(abs((fractions.first ?? 0) - (fractions.last ?? 1)) < 0.000001, "waveform loops without a height jump", failures: &failures)
                expect((fractions.max() ?? 0) - (fractions.min() ?? 0) > 0.2, "waveform retains visible motion", failures: &failures)
            }
        }
    }

    private static func checkControlSurfaceInteraction(failures: inout [String]) {
        let size = CGSize(width: 68, height: 144)
        expect(ControlSliderAxis.vertical.fraction(at: CGPoint(x: 34, y: 0), in: size) == 1, "vertical control top is maximum", failures: &failures)
        expect(ControlSliderAxis.vertical.fraction(at: CGPoint(x: 34, y: 144), in: size) == 0, "vertical control bottom is zero", failures: &failures)
        expect(ControlSliderAxis.vertical.fraction(at: CGPoint(x: 34, y: -50), in: size) == 1, "drag outside control is clamped", failures: &failures)
        expect(ControlSliderAxis.horizontal.fraction(at: CGPoint(x: 34, y: 72), in: size) == 0.5, "keyboard control maps horizontal position", failures: &failures)

        var scroll = ControlScrollAccumulator()
        expect(scroll.consume(deltaX: 120, deltaY: 4, isPrecise: true, isMomentum: false) == nil, "Spaces swipe does not change hardware", failures: &failures)
        expect(scroll.consume(deltaX: 0, deltaY: 24, isPrecise: true, isMomentum: true) == nil, "momentum cannot keep changing a control", failures: &failures)
        expect(scroll.consume(deltaX: 0, deltaY: 6, isPrecise: true, isMomentum: false) == nil, "small vertical motion accumulates", failures: &failures)
        expect(scroll.consume(deltaX: 0, deltaY: 6, isPrecise: true, isMomentum: false) == 1, "intentional vertical scroll increments one step", failures: &failures)
        expect(scroll.consume(deltaX: 0, deltaY: -1, isPrecise: false, isMomentum: false) == -1, "mouse wheel decrements one step", failures: &failures)
    }

    private static func checkQuickSettingsAndAudioOutput(failures: inout [String]) {
        final class MockHardwareBackend: HardwareControlBackend {
            var onExternalChange: (() -> Void)?
            var display = DisplayBrightnessState(
                displayID: 1,
                displayName: "내장 Liquid Retina XDR",
                kind: .builtIn,
                brightness: 0.6,
                isSupported: true,
                statusNote: nil
            )
            var keyboard = KeyboardBacklightState(
                keyboardID: 1,
                isSupported: true,
                brightness: 0.4,
                isAutoBrightnessEnabled: true,
                statusNote: nil
            )
            var audio = AudioOutputState(
                deviceID: 10,
                deviceName: "MacBook Pro 스피커",
                transportKind: .builtIn,
                isSupported: true,
                volume: 0.5,
                isMuted: false
            )

            func readDisplayState(preferredScreen: NSScreen?) -> DisplayBrightnessState { display }
            func setDisplayBrightness(_ value: Float, displayID: CGDirectDisplayID) -> Bool {
                guard display.isSupported else { return false }
                display.brightness = value
                return true
            }
            func readKeyboardState() -> KeyboardBacklightState { keyboard }
            func setKeyboardBrightness(_ value: Float, keyboardID: UInt64) -> Bool {
                guard keyboard.isSupported else { return false }
                keyboard.brightness = value
                return true
            }
            func setKeyboardAutoBrightness(_ enabled: Bool, keyboardID: UInt64) -> Bool {
                guard keyboard.isSupported else { return false }
                keyboard.isAutoBrightnessEnabled = enabled
                return true
            }
            func readAudioState() -> AudioOutputState { audio }
            func setAudioVolume(_ value: Float) -> Bool {
                guard audio.isSupported else { return false }
                audio.volume = value
                if value > 0.005 { audio.isMuted = false }
                return true
            }
            func setAudioMuted(_ muted: Bool) -> Bool {
                guard audio.isSupported else { return false }
                audio.isMuted = muted
                return true
            }
        }

        let mockHW = MockHardwareBackend()
        let hwService = HardwareControlService(backend: mockHW, observeSystemNotifications: false)
        hwService.start()
        var unchangedHardwareNotifications = 0
        let unchangedHardwareObserver = hwService.objectWillChange.sink { unchangedHardwareNotifications += 1 }
        hwService.refreshFromSystem()
        mockHW.onExternalChange?()
        expect(unchangedHardwareNotifications == 0, "unchanged hardware reads do not redraw controls", failures: &failures)
        unchangedHardwareObserver.cancel()
        expect(abs(hwService.displayState.brightness - 0.6) < 0.001, "initial display brightness read", failures: &failures)
        hwService.setDisplayBrightness(Float(0.85))
        expect(abs(mockHW.display.brightness - 0.85) < 0.001, "display slider updates backend brightness", failures: &failures)
        hwService.setDisplayBrightness(0.371)
        hwService.setDisplayBrightness(0.374)
        expect(abs(mockHW.display.brightness - 0.374) < 0.00001, "display drag preserves continuous fractional levels", failures: &failures)
        let displayWrites = hwService.displayWriteCount
        hwService.setDisplayBrightness(0.374)
        expect(hwService.displayWriteCount == displayWrites, "identical continuous display value is not written twice", failures: &failures)

        // Unsupported external display state
        mockHW.display = DisplayBrightnessState(
            displayID: 2,
            displayName: "외장 모니터",
            kind: .externalUnsupported,
            brightness: 0.5,
            isSupported: false,
            statusNote: "외장 모니터 밝기 제어 미지원"
        )
        hwService.refreshFromSystem()
        expect(!hwService.displayBrightness.isSupported, "unsupported external display disables slider", failures: &failures)
        hwService.setDisplayBrightness(Float(0.2))
        expect(abs(mockHW.display.brightness - 0.5) < 0.001, "disabled display slider does not mutate brightness", failures: &failures)

        expect(HardwareLevelPolicy.clamp(1.2) == 1, "continuous hardware maximum is clamped", failures: &failures)
        expect(HardwareLevelPolicy.clamp(-0.1) == 0, "continuous hardware minimum is clamped", failures: &failures)

        // External values stay untouched; discrete input adjusts relative to that value.
        mockHW.audio.volume = 0.375
        hwService.refreshFromSystem()
        expect(abs(hwService.audioState.volume - 0.375) < 0.001, "external 37.5% audio volume is preserved without auto-snapping", failures: &failures)
        hwService.stepAudioVolume(by: 1)
        expect(abs(mockHW.audio.volume - 0.385) < 0.001, "fine input adjusts 37.5% to 38.5% without snapping", failures: &failures)
        mockHW.audio.volume = 0.375
        hwService.refreshFromSystem()
        hwService.stepAudioVolume(by: -1)
        expect(abs(mockHW.audio.volume - 0.365) < 0.001, "fine input adjusts 37.5% to 36.5% without snapping", failures: &failures)

        hwService.setAudioVolume(0.371)
        hwService.setAudioVolume(0.374)
        expect(abs(mockHW.audio.volume - 0.374) < 0.00001, "media volume preserves continuous fractional levels", failures: &failures)
        hwService.setKeyboardBacklight(0.231)
        hwService.setKeyboardBacklight(0.237)
        expect(abs(mockHW.keyboard.brightness - 0.237) < 0.00001, "keyboard backlight preserves continuous fractional levels", failures: &failures)

        var inputTime: TimeInterval = 0
        var writes: [Double] = []
        let input = ContinuousControlInput(now: { inputTime })
        input.submit(0.371) { writes.append($0) }
        inputTime = 0.002
        input.submit(0.372) { writes.append($0) }
        inputTime = 0.004
        input.submit(0.374) { writes.append($0) }
        expect(writes == [0.371], "dense drag samples are coalesced before hardware IO", failures: &failures)
        input.finish()
        expect(writes == [0.371, 0.374], "ending drag flushes the final fractional value", failures: &failures)

        hwService.setKeyboardBrightness(Float(0.75))
        expect(abs(mockHW.keyboard.brightness - 0.75) < 0.001, "keyboard backlight slider updates backend", failures: &failures)
        hwService.toggleAudioMute()
        expect(hwService.audioState.isMuted, "audio mute toggle updates state", failures: &failures)

        // CoreAudio Bluetooth audio output switching remains supported after Bluetooth device management removal
        mockHW.audio = AudioOutputState(
            deviceID: 22,
            deviceName: "AirPods Pro",
            transportKind: .bluetooth,
            isSupported: true,
            volume: 0.65,
            isMuted: false
        )
        mockHW.onExternalChange?()
        hwService.refreshFromSystem()
        expect(
            hwService.audioState.deviceID == 22
                && hwService.audioState.deviceName == "AirPods Pro"
                && hwService.audioState.transportKind == .bluetooth,
            "switching CoreAudio output to Bluetooth audio device updates active audio state",
            failures: &failures
        )
    }

    private static func checkClipboardHistoryAndEncryption(failures: inout [String]) {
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

    private static func checkTabTransitionAndCalendarScroll(failures: inout [String]) {
        // 1. Top-level tabs are strictly 홈 / 미디어 / 보관함 (정리 removed)
        expect(
            IslandExpandedTab.allCases.map(\.rawValue) == ["홈", "미디어", "보관함"],
            "3 top-level tabs configured as 홈 / 미디어 / 보관함 without 정리",
            failures: &failures
        )

        // 2. Shell expansion stays 1.0 across all expanded tab heights (.media 222pt, .shelf 268pt, .home 312pt)
        // so switching from .media or .shelf to .home never drops expansion below 1.0 or snaps shoulders/opacity
        let geometry = NotchGeometry(
            screenFrame: NSRect(x: 0, y: 0, width: 1_512, height: 982),
            hasPhysicalNotch: true,
            physicalNotchWidth: 184,
            physicalNotchHeight: 32
        )
        let collapsedSize = geometry.size(for: .collapsed, activity: .none)
        let mediaExpandedSize = geometry.size(for: .expanded, activity: .none, activeTab: .media)
        let shelfExpandedSize = geometry.size(for: .expanded, activity: .none, activeTab: .shelf)
        let homeExpandedSize = geometry.size(for: .expanded, activity: .none, activeTab: .home)

        expect(
            IslandRootView.shellExpansion(for: collapsedSize, geometry: geometry, collapsedActivity: .none) == 0,
            "collapsed size yields 0.0 shellExpansion",
            failures: &failures
        )
        expect(
            IslandRootView.shellExpansion(for: mediaExpandedSize, geometry: geometry, collapsedActivity: .none) == 1.0,
            "media expanded size yields 1.0 shellExpansion",
            failures: &failures
        )
        expect(
            IslandRootView.shellExpansion(for: shelfExpandedSize, geometry: geometry, collapsedActivity: .none) == 1.0,
            "shelf expanded size yields 1.0 shellExpansion",
            failures: &failures
        )
        expect(
            IslandRootView.shellExpansion(for: homeExpandedSize, geometry: geometry, collapsedActivity: .none) == 1.0,
            "home expanded size yields 1.0 shellExpansion",
            failures: &failures
        )

        // Mid-transition height between .media (222pt) and .home (312pt) also keeps shellExpansion == 1.0
        let midTabSwitchSize = NSSize(width: mediaExpandedSize.width, height: 250)
        expect(
            IslandRootView.shellExpansion(for: midTabSwitchSize, geometry: geometry, collapsedActivity: .none) == 1.0,
            "mid-transition height between .media and .home keeps shellExpansion at 1.0 without snapping",
            failures: &failures
        )

        // 3. CalendarService preserves all 3+ events on the selected day for vertical scrolling without truncating to 2
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: "ko_KR")
        cal.firstWeekday = 1
        let today = cal.date(from: DateComponents(year: 2026, month: 10, day: 21, hour: 9, minute: 0)) ?? Date()
        let dayStart = cal.startOfDay(for: today)
        let threeEvents: [CalendarEventItem] = [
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
                title: "릴리스 점검 미팅",
                startDate: dayStart.addingTimeInterval(17 * 3600),
                endDate: dayStart.addingTimeInterval(18 * 3600),
                isAllDay: false,
                calendarColor: .systemOrange,
                calendarTitle: "개발"
            )
        ]
        let calService = CalendarService(
            calendarProvider: { cal },
            nowProvider: { today },
            customEventFetcher: { _, _, completion in
                completion(threeEvents)
            }
        )
        calService.start()
        expect(
            calService.selectedDayEvents.count == 3
                && calService.selectedDayEvents.map(\.id) == ["ev-1", "ev-2", "ev-3"],
            "CalendarService exposes all 3 selected-day events in chronological order for scrolling",
            failures: &failures
        )
    }

    private static func checkShaderAndTopNotchBlackout(failures: inout [String]) {
        let brightAccent = MediaAccent(red: 0.98, green: 0.95, blue: 0.92)
        let palette = NotchOklabPalette.from(accent: brightAccent)
        expect(palette.primary.L <= 0.45 && palette.secondary.L <= 0.45, "shader Oklab palette caps luminance for bright album covers", failures: &failures)
        expect(palette.primary.chroma <= 0.145, "shader Oklab palette caps chroma to prevent neon clipping", failures: &failures)

        // Top notch seamless blackout invariant: y <= notchHeight + 10pt must have 0 shader alpha -> pure #000000 RGB
        let notchHeight: CGFloat = 34
        for testY: CGFloat in [0, 12, 24, 34, 44] {
            let alpha = NotchShaderField.topNotchBlackoutAlpha(yFromTop: testY, notchHeight: notchHeight, totalHeight: 222)
            let rgb = NotchShaderField.sampleRGB(
                normalizedX: 0.5,
                yFromTop: testY,
                notchHeight: notchHeight,
                totalHeight: 222,
                palette: palette,
                phase: 2.5
            )
            expect(
                alpha == 0 && rgb.red == 0 && rgb.green == 0 && rgb.blue == 0,
                "shader top edge at y=\(testY) remains 100% pure black (#000000) for physical notch continuity",
                failures: &failures
            )
        }

        // Visible FlowingGradient in lower media body & WCAG text contrast >= 4.5:1
        let vibrantAccent = MediaAccent(red: 0.92, green: 0.34, blue: 0.18)
        let vibrantPalette = NotchOklabPalette.from(accent: vibrantAccent)
        let sampleTimestamps: [Double] = [0.0, 0.8, 1.6, 2.4]
        var sampledColors: [(red: Double, green: Double, blue: Double)] = []
        for t in sampleTimestamps {
            let rgb = NotchShaderField.sampleRGB(
                normalizedX: 0.56,
                yFromTop: 155,
                notchHeight: notchHeight,
                totalHeight: 222,
                palette: vibrantPalette,
                phase: t
            )
            sampledColors.append(rgb)
            let maxChannel = max(rgb.red, max(rgb.green, rgb.blue))
            expect(maxChannel > 0.14, "FlowingGradient at t=\(t) is unmistakably visible on screen (maxChannel=\(maxChannel))", failures: &failures)
            let contrast = NotchShaderField.whiteTextContrastRatio(over: rgb)
            expect(contrast >= 4.5, "WCAG contrast ratio with primary white text >= 4.5:1 at t=\(t) (got \(contrast))", failures: &failures)
        }
        if sampledColors.count >= 2 {
            let diff01 = abs(sampledColors[0].red - sampledColors[1].red)
                + abs(sampledColors[0].green - sampledColors[1].green)
                + abs(sampledColors[0].blue - sampledColors[1].blue)
            let diff12 = abs(sampledColors[1].red - sampledColors[2].red)
                + abs(sampledColors[1].green - sampledColors[2].green)
                + abs(sampledColors[1].blue - sampledColors[2].blue)
            expect(diff01 > 0.01 && diff12 > 0.01, "FlowingGradient evolves visibly across t=0.0, 0.8, 1.6, 2.4", failures: &failures)
        }

        // Phase continuity across pause/resume (never resets to 0)
        let interpolator = NotchShaderPhaseInterpolator(initialPalette: vibrantPalette)
        _ = interpolator.step(now: 10.0, isAnimatingPhase: true)
        _ = interpolator.step(now: 10.08, isAnimatingPhase: true)
        _ = interpolator.step(now: 10.16, isAnimatingPhase: true)
        let playingPhase = interpolator.phase
        expect(playingPhase > 0.1, "shader phase advances while playing", failures: &failures)
        _ = interpolator.step(now: 10.24, isAnimatingPhase: false)
        expect(interpolator.phase == playingPhase, "shader phase never resets or jumps backward on pause", failures: &failures)

        // Critically-damped panel spring velocity continuity on mid-flight reversal
        let collapsedFrame = NSRect(x: 650, y: 948, width: 212, height: 34)
        let expandedFrame = NSRect(x: 526, y: 692, width: 460, height: 290)
        var spring = PanelFrameSpringAnimator(initialFrame: collapsedFrame)
        spring.retarget(to: expandedFrame, targetExpanded: true)
        let midFrame = spring.step(dt: 0.05)
        let preReversalVelocity = spring.widthSpring.velocity
        expect(midFrame.width > collapsedFrame.width && midFrame.width < expandedFrame.width && preReversalVelocity > 0, "panel spring advances smoothly toward expanded target", failures: &failures)
        expect(abs(midFrame.maxY - collapsedFrame.maxY) < 0.01 && abs(midFrame.midX - collapsedFrame.midX) < 0.01, "panel spring locks top maxY and horizontal midX", failures: &failures)
        // Reverse mid-flight back to collapsed: position is unchanged on retarget and forward velocity smoothly decelerates
        spring.retarget(to: collapsedFrame, targetExpanded: false)
        expect(abs(spring.currentFrame.width - midFrame.width) < 0.001 && abs(spring.widthSpring.velocity - preReversalVelocity) < 0.001, "panel spring preserves exact position and velocity at reversal instant", failures: &failures)
        let afterReversalFrame = spring.step(dt: 1.0 / 120.0)
        expect(afterReversalFrame.width > midFrame.width && abs(afterReversalFrame.width - midFrame.width) < 18.0 && spring.widthSpring.velocity < preReversalVelocity, "panel spring preserves position and velocity on mid-flight reversal without jumping", failures: &failures)

        // Activity policy pauses timeline when collapsed, non-media tab, reduce motion, low power, or system sleep
        expect(
            !NotchShaderActivityPolicy.shouldAnimate(
                presentation: .collapsed,
                activeTab: .media,
                isPlaying: true,
                reduceMotion: false,
                isLowPowerMode: false,
                isSystemSleeping: false
            ),
            "shader timeline stops when notch is collapsed",
            failures: &failures
        )
        expect(
            !NotchShaderActivityPolicy.shouldAnimate(
                presentation: .expanded,
                activeTab: .home,
                isPlaying: true,
                reduceMotion: false,
                isLowPowerMode: false,
                isSystemSleeping: false
            ),
            "shader timeline stops on non-media tabs",
            failures: &failures
        )
    }

    private static func expect(
        _ condition: @autoclosure () -> Bool,
        _ message: String,
        failures: inout [String]
    ) {
        if !condition() { failures.append(message) }
    }
}
