import AppKit

enum MediaSourceIconResolver {
    static let youTubeMusicBundleIdentifier =
        "com.google.Chrome.app.cinhimbnkkaeohfgghhklpknlkffjgod"

    private static let cache = NSCache<NSString, NSImage>()
    private static var missingKeys: Set<String> = []
    private static let lock = NSLock()

    static func preferredBundleIdentifiers(
        sourceName: String,
        bundleIdentifier: String,
        parentBundleIdentifier: String
    ) -> [String] {
        var candidates: [String] = []
        switch sourceName {
        case "YouTube Music":
            candidates.append(youTubeMusicBundleIdentifier)
            candidates.append("com.google.youtube.music")
        case "Spotify":
            candidates.append("com.spotify.client")
        case "Apple Music":
            candidates.append("com.apple.Music")
        default:
            break
        }
        candidates.append(bundleIdentifier)
        candidates.append(parentBundleIdentifier)

        var seen: Set<String> = []
        return candidates.filter { identifier in
            let value = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty else { return false }
            return seen.insert(value.lowercased()).inserted
        }
    }

    static func icon(for track: NowPlayingTrack) -> NSImage? {
        let fastKey = "\(track.sourceName)\u{1F}\(track.bundleIdentifier)\u{1F}\(track.parentBundleIdentifier)" as NSString
        if let cached = cache.object(forKey: fastKey) { return cached }

        lock.lock()
        let isKnownMissing = missingKeys.contains(fastKey as String)
        lock.unlock()
        if isKnownMissing { return nil }

        let identifiers = preferredBundleIdentifiers(
            sourceName: track.sourceName,
            bundleIdentifier: track.bundleIdentifier,
            parentBundleIdentifier: track.parentBundleIdentifier
        )
        let cacheKey = ([track.sourceName] + identifiers).joined(separator: "\u{1F}")
        if let cached = cache.object(forKey: cacheKey as NSString) {
            cache.setObject(cached, forKey: fastKey)
            return cached
        }

        for identifier in identifiers {
            if let url = NSWorkspace.shared.urlForApplication(
                withBundleIdentifier: identifier
            ) {
                let image = NSWorkspace.shared.icon(forFile: url.path)
                cache.setObject(image, forKey: cacheKey as NSString)
                cache.setObject(image, forKey: fastKey)
                return image
            }

            // A browser/PWA can already be running before Launch Services has
            // registered a stable application URL for its child bundle.
            if let image = NSRunningApplication
                .runningApplications(withBundleIdentifier: identifier)
                .first?
                .icon {
                cache.setObject(image, forKey: cacheKey as NSString)
                cache.setObject(image, forKey: fastKey)
                return image
            }
        }

        if track.sourceName == "YouTube Music",
           let image = youTubeMusicIconFromCommonLocation() ?? fallbackYouTubeMusicIcon() {
            cache.setObject(image, forKey: cacheKey as NSString)
            cache.setObject(image, forKey: fastKey)
            return image
        }

        // Unknown players still receive a stable media-app badge instead of
        // leaving a visually broken empty corner.
        if let image = NSImage(
            systemSymbolName: "play.square.stack.fill",
            accessibilityDescription: nil
        ) {
            cache.setObject(image, forKey: cacheKey as NSString)
            cache.setObject(image, forKey: fastKey)
            return image
        }

        lock.lock()
        missingKeys.insert(fastKey as String)
        missingKeys.insert(cacheKey)
        lock.unlock()
        return nil
    }

    private static func youTubeMusicIconFromCommonLocation() -> NSImage? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let candidates = [
            home.appendingPathComponent(
                "Applications/Chrome Apps.localized/YouTube Music.app",
                isDirectory: true
            ),
            URL(fileURLWithPath: "/Applications/YouTube Music.app", isDirectory: true)
        ]
        for url in candidates where FileManager.default.fileExists(atPath: url.path) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return nil
    }

    private static func fallbackYouTubeMusicIcon() -> NSImage? {
        let size = NSSize(width: 128, height: 128)
        let image = NSImage(size: size)
        image.lockFocus()
        defer { image.unlockFocus() }

        NSColor(calibratedRed: 1, green: 0.02, blue: 0.12, alpha: 1).setFill()
        NSBezierPath(ovalIn: NSRect(origin: .zero, size: size)).fill()
        NSColor.white.withAlphaComponent(0.95).setStroke()
        let ring = NSBezierPath(ovalIn: NSRect(x: 29, y: 29, width: 70, height: 70))
        ring.lineWidth = 5
        ring.stroke()
        NSColor.white.setFill()
        let play = NSBezierPath()
        play.move(to: NSPoint(x: 57, y: 46))
        play.line(to: NSPoint(x: 57, y: 82))
        play.line(to: NSPoint(x: 84, y: 64))
        play.close()
        play.fill()
        return image
    }
}
