import AppKit
import Observation
import CryptoKit
import Darwin
import Foundation
import os
import ImageIO
import SwiftUI

nonisolated struct MediaRemoteResources: Sendable {
    let script: URL
    let framework: URL
    let testClient: URL?

    static func locate(bundle: Bundle = .main) -> MediaRemoteResources? {
        if let resources = bundle.resourceURL {
            let directory = resources.appendingPathComponent("MediaRemoteAdapter", isDirectory: true)
            if let located = bundledResources(in: directory) { return located }
        }

        // SwiftPM command-line builds do not have an app resource directory.
        // Keep diagnostics usable from the source tree without affecting the
        // paths used by the packaged application.
        let sourceRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let script = sourceRoot
            .appendingPathComponent("Vendor/MediaRemoteAdapter/mediaremote-adapter.pl")
        let buildDirectory = sourceRoot
            .appendingPathComponent(".build/mediaremote-adapter", isDirectory: true)
        let framework = buildDirectory
            .appendingPathComponent("MediaRemoteAdapter.framework", isDirectory: true)
        guard FileManager.default.isReadableFile(atPath: script.path),
              FileManager.default.isReadableFile(
                atPath: framework.appendingPathComponent("MediaRemoteAdapter").path
              )
        else { return nil }

        let testClient = buildDirectory.appendingPathComponent("MediaRemoteAdapterTestClient")
        return MediaRemoteResources(
            script: script,
            framework: framework,
            testClient: FileManager.default.isExecutableFile(atPath: testClient.path) ? testClient : nil
        )
    }

    private static func bundledResources(in directory: URL) -> MediaRemoteResources? {
        let script = directory.appendingPathComponent("mediaremote-adapter.pl")
        let framework = directory.appendingPathComponent("MediaRemoteAdapter.framework", isDirectory: true)
        guard FileManager.default.isReadableFile(atPath: script.path),
              FileManager.default.isReadableFile(
                atPath: framework.appendingPathComponent("MediaRemoteAdapter").path
              )
        else { return nil }

        let testClient = directory.appendingPathComponent("MediaRemoteAdapterTestClient")
        return MediaRemoteResources(
            script: script,
            framework: framework,
            testClient: FileManager.default.isExecutableFile(atPath: testClient.path) ? testClient : nil
        )
    }
}

