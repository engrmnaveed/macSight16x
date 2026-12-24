// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightUpdates
import Testing

/// What the pinned archive really holds. An archive that brings another release than the one named here, or a program
/// nobody has looked at, fails until somebody has (docs/engineering/updates.md §2).
struct UpdateLibraryTests {
    @Test func `the library is the release that is pinned`() {
        #expect(UpdateLibrary.release == "2.10.1")
        #expect(UpdateLibrary.bundle.bundleIdentifier == "org.sparkle-project.Sparkle")
    }

    @Test func `the library holds the programs that were looked at and no other`() throws {
        let framework = UpdateLibrary.bundle.bundleURL.resolvingSymlinksInPath()
        let keys: Set<URLResourceKey> = [.isRegularFileKey]
        let files = try #require(FileManager.default.enumerator(at: framework, includingPropertiesForKeys: Array(keys)))
        var programs: [String] = []
        for case let file as URL in files where try file.resourceValues(forKeys: keys).isRegularFile == true {
            if try Self.isProgram(file) {
                programs.append(file.lastPathComponent)
            }
        }
        #expect(programs.sorted() == ["Autoupdate", "Downloader", "Installer", "Sparkle", "Updater"])
    }

    /// The license asks that its text goes with every copy, and `NOTICE` holds it for the release it names.
    @Test func `the notices name the release that is linked`() throws {
        let notice = try String(contentsOf: Self.noticeURL, encoding: .utf8)
        let release = try #require(UpdateLibrary.release)
        #expect(notice.contains("Sparkle (https://github.com/sparkle-project/Sparkle), version \(release), used by\n"))
    }

    /// Whether a file starts as a Mach-O file does, for one architecture or for several.
    private static func isProgram(_ file: URL) throws -> Bool {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let start = try handle.read(upToCount: 4).map(Array.init) ?? []
        return [[0xCF, 0xFA, 0xED, 0xFE], [0xCA, 0xFE, 0xBA, 0xBE], [0xCA, 0xFE, 0xBA, 0xBF]].contains(start)
    }

    /// This file is `Packages/SightUpdates/Tests/SightUpdatesTests/UpdateLibraryTests.swift`, five levels below the
    /// repository's root.
    private static let noticeURL = (0 ..< 5)
        .reduce(URL(filePath: #filePath)) { url, _ in url.deletingLastPathComponent() }
        .appending(path: "NOTICE")
}
