// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// Who may make and start the updater: one place each, so that no part of the app can ask for updates around the
/// model, which starts it only once the person was told (docs/engineering/views.md §19.1). The code is read as text,
/// so this finds what is written plainly, and not what somebody hides.
struct UpdateStartTests {
    // Reads: App

    /// Every Swift file that can name an updater: this package's, the model's and the app's. No other module may import
    /// the library or this package (`Scripts/check-imports.swift`).
    private static func sources() throws -> [(name: String, text: String)] {
        let root = (0 ..< 5).reduce(URL(filePath: #filePath)) { url, _ in url.deletingLastPathComponent() }
        var found: [(String, String)] = []
        for folder in ["App", "Packages/SightUpdates/Sources", "Packages/SightPresentation/Sources"] {
            let files = FileManager.default.enumerator(
                at: root.appending(path: folder), includingPropertiesForKeys: nil
            )
            while let file = files?.nextObject() as? URL {
                guard file.pathExtension == "swift" else { continue }
                try found.append((file.lastPathComponent, String(contentsOf: file, encoding: .utf8)))
            }
        }
        return found
    }

    @Test func `one file makes the library's updater, and one other the only word to start it`() throws {
        let sources = try Self.sources()
        // The folders are there and were read.
        #expect(sources.contains { $0.name == "SparkleUpdater.swift" })
        #expect(sources.contains { $0.name == "AppDelegate.swift" })
        func files(with text: String) -> [String] {
            sources.filter { $0.text.contains(text) }.map(\.name).sorted()
        }
        #expect(files(with: "SPUUpdater(") == ["SparkleUpdater.swift"])
        #expect(files(with: "case .start: service?.start()") == ["AppUpdates.swift"])
        // The library's ready-made controllers start an updater when they are made.
        for other in ["SPUStandardUpdaterController", "SPUStandardUserDriver", "SUUpdater"] {
            #expect(files(with: other).isEmpty)
        }
        // The app has one line that makes the updater, and that line gives it to `AppUpdates` and to nothing else.
        let app = try #require(sources.first { $0.name == "AppUpdates+App.swift" })
        #expect(files(with: "SparkleUpdater(") == [app.name])
        #expect(files(with: "import SightUpdates") == [app.name])
        #expect(app.text.components(separatedBy: "SparkleUpdater").count == 2)
        #expect(app.text.contains("            makeService: { SparkleUpdater(storage: UserDefaults.standard) }\n"))
    }
}
