import AppKit
import Foundation

enum MediaAppActivator {
    /// Brings the application currently playing the track to the foreground.
    /// If YouTube Music is playing in Chrome or as a PWA, focuses that specific window and tab.
    static func activate(for track: NowPlayingTrack) {
        if track.sourceName == "YouTube Music" {
            activateYouTubeMusic(track: track)
            return
        }

        activateGenericPlayer(track: track)
    }

    private static func activateYouTubeMusic(track: NowPlayingTrack) {
        // 1. Check if a dedicated YouTube Music PWA / standalone application is already running
        let pwaBundleIDs = [
            MediaSourceIconResolver.youTubeMusicBundleIdentifier,
            "com.google.youtube.music",
            "com.github.th-ch.youtube-music"
        ]
        for bundleID in pwaBundleIDs {
            if let runningPWA = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
                runningPWA.activate()
                return
            }
        }

        if let runningApp = NSWorkspace.shared.runningApplications.first(where: {
            $0.localizedName?.localizedCaseInsensitiveContains("YouTube Music") == true ||
            $0.bundleIdentifier?.localizedCaseInsensitiveContains("youtubemusic") == true
        }) {
            runningApp.activate()
            return
        }

        // 2. Search running Google Chrome windows for a music.youtube.com tab via AppleScript
        DispatchQueue.global(qos: .userInitiated).async {
            let scriptSource = """
            tell application "Google Chrome"
                if it is running then
                    repeat with browserWindow in windows
                        set tabIndex to 1
                        repeat with browserTab in tabs of browserWindow
                            set tabURL to URL of browserTab
                            if tabURL starts with "https://music.youtube.com" then
                                set active tab index of browserWindow to tabIndex
                                set index of browserWindow to 1
                                activate
                                return true
                            end if
                            set tabIndex to tabIndex + 1
                        end repeat
                    end repeat
                end if
            end tell
            return false
            """

            if let script = NSAppleScript(source: scriptSource) {
                var errorInfo: NSDictionary?
                let result = script.executeAndReturnError(&errorInfo)
                if errorInfo == nil && result.booleanValue {
                    return
                }
            }

            // 3. Fallback: activate the browser application if known, or open YouTube Music in default browser
            DispatchQueue.main.async {
                let candidates = [track.bundleIdentifier, track.parentBundleIdentifier]
                for bundleID in candidates where !bundleID.isEmpty {
                    if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
                        app.activate()
                        return
                    }
                }

                if let url = URL(string: "https://music.youtube.com") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }

    private static func activateGenericPlayer(track: NowPlayingTrack) {
        let identifiers = MediaSourceIconResolver.preferredBundleIdentifiers(
            sourceName: track.sourceName,
            bundleIdentifier: track.bundleIdentifier,
            parentBundleIdentifier: track.parentBundleIdentifier
        )

        for bundleID in identifiers {
            if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first {
                app.activate()
                return
            }
        }

        // If not running, attempt to open the application by bundle ID
        for bundleID in identifiers {
            if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
                return
            }
        }

        // Scheme fallback for major services
        if track.sourceName == "Spotify", let spotifyURL = URL(string: "spotify:") {
            NSWorkspace.shared.open(spotifyURL)
        } else if track.sourceName == "Apple Music", let musicURL = URL(string: "music:") {
            NSWorkspace.shared.open(musicURL)
        }
    }
}
