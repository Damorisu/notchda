# Repository Guidelines

## Project Structure & Module Organization

Notchda is a Swift 6.2 (Swift 6 language mode, MainActor default isolation), macOS 14+ menu-bar application. Production code lives in `Sources/Notchda/`. Keep AppKit panel lifecycle in `NotchPanelController.swift`, the island root, shell, and design tokens in `IslandView.swift`, the header ears in `IslandHeaderView.swift`, and each surface in its own `Island{Collapsed,Home,Media,Shelf}View.swift`, and media transport/presentation logic in `NowPlayingService.swift` and `MediaPresentationCoordinator.swift`. MediaRemote process and stream parsing live in `MediaRemoteStream.swift`. Tests are in `Tests/NotchdaTests/`. App metadata is under `Config/`; build and diagnostic helpers are under `scripts/`. The pinned MediaRemote bridge and its license live in `Vendor/MediaRemoteAdapter/`. Do not commit generated `.build/` or `build/` contents.

## Build, Test, and Development Commands

- `swift run Notchda`: build and launch the development executable.
- `./scripts/check.sh`: perform a debug build and run the bundled deterministic self-check.
- `swift test`: run the Swift Testing suite (needs Xcode 26+).
- `./scripts/build-app.sh`: build, package, sign, and place `Notchda.app` in `build/`.
- `build/Notchda.app/Contents/MacOS/Notchda --media-check`: verify the packaged MediaRemote adapter.
- `.../Notchda --animation-demo`: exercise notch, track-transition, and seek-hover animations without network input.

## Coding Style & Naming Conventions

Use four-space indentation and follow existing Swift API design: `UpperCamelCase` for types, `lowerCamelCase` for properties/functions, and descriptive enum cases. Prefer small private views and focused services over adding unrelated state to `AppState`. Keep UI mutations on the main queue and parsing/process work on dedicated queues. No formatter is configured; match surrounding layout and keep builds warning-free.

Models are `@Observable`; AppKit code observes them with `observe(...)` from `MainActorTasks.swift`. Background or C callbacks must be created in `nonisolated` code.

## UI & Design Principles

Avoid excessive text, explanatory clutter, decorative gradients, or superfluous visual noise. Keep user-facing strings concise, clean, and unobtrusive. Maintain a strictly minimal, pure black aesthetic that integrates seamlessly with the physical hardware notch. Prioritize essential media controls and clean typographic hierarchy over decorative, busy, or over-engineered elements.

## Testing Guidelines

Name Swift Testing `@Test` functions `testExpectedBehavior`. Add deterministic regression coverage for metadata fragmentation, reused media IDs, inherited artwork, seek state, and rapid next/previous input. Avoid tests that require a signed-in browser or live network. Update `SelfCheck.swift` for critical behavior that must also be testable from the packaged app.

## Commit & Pull Request Guidelines

Git history is unavailable in this checkout. Use short imperative commits, optionally prefixed by scope, such as `media: stabilize artwork updates`. Pull requests should explain behavior changes, list verification commands, and include screenshots or recordings for notch geometry or animation changes. Call out new permissions, private-framework changes, and vendor modifications explicitly.

## Security & Configuration

Never add cookies, OAuth tokens, API keys, or private user media data. Keep Chrome automation limited to focusing the active YouTube Music window/tab, document any new `Info.plist` permission, and preserve the vendored BSD license and `UPSTREAM.md` notes.
