// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightExplain
import Testing

/// Which macOS a newer version needs comes over the network, so only its exact shape counts.
struct UpdateMacOSTests {
    /// Each with how it reads as the first version of several, and as the last.
    @Test(arguments: [
        ("27", "27", "27.0"), ("27.0", "27", "27.0"), ("27.0.0", "27", "27.0"), ("26.4", "26.4", "26.4"),
        ("26.4.0", "26.4", "26.4"), ("26.4.1", "26.4.1", "26.4.1"), ("26.0.1", "26.0.1", "26.0.1"),
        ("30.10", "30.10", "30.10"), ("999.999.999", "999.999.999", "999.999.999"),
    ])
    func `one to three numbers are a version of macOS`(text: String, first: String, last: String) {
        let version = UpdateMacOS(text)
        #expect(version?.text == text)
        #expect(version?.asFirst == first)
        #expect(version?.asLast == last)
    }

    @Test(arguments: [
        "", " ", "27.", ".27", "27..1", "27.0.0.0", "027", "27.01", "1000", "macOS 27", "27 ", "27\n", "-27", "27b",
        "27,1", "27.0\u{202E}", "\u{FF12}7", "\u{0662}\u{0667}", "$(MACOSX_DEPLOYMENT_TARGET)",
    ])
    func `anything else is none`(text: String) {
        #expect(UpdateMacOS(text) == nil)
    }

    // MARK: - Beside this Mac's

    @Test func `a Mac's own version is one too`() {
        let mac = OperatingSystemVersion(majorVersion: 26, minorVersion: 4, patchVersion: 1)
        #expect(UpdateMacOS(mac).text == "26.4.1")
        #expect(UpdateMacOS(mac) == UpdateMacOS("26.4.1"))
    }

    /// By their numbers and not as texts: 26.10 came after 26.9.
    @Test(arguments: [
        ("26.4", "27"), ("26.4.1", "26.4.2"), ("26.9", "26.10"), ("26", "26.0.1"), ("26.4", "26.4.1"), ("9.4", "26"),
    ])
    func `an older version of macOS comes before a newer one`(older: String, newer: String) throws {
        let (older, newer) = try (#require(UpdateMacOS(older)), #require(UpdateMacOS(newer)))
        #expect(older.isOlder(than: newer))
        #expect(!newer.isOlder(than: older))
    }

    @Test(arguments: [("26", "26.0"), ("26.4", "26.4.0"), ("27", "27.0.0"), ("26.4.1", "26.4.1")])
    func `a number that is left out is a zero`(one: String, other: String) throws {
        let (one, other) = try (#require(UpdateMacOS(one)), #require(UpdateMacOS(other)))
        #expect(!one.isOlder(than: other))
        #expect(!other.isOlder(than: one))
    }

    // MARK: - Kept and read again

    @Test(arguments: [
        UpdateObstacle.needsNewerMacOS(from: UpdateMacOS("27.0")), .needsNewerMacOS(from: nil),
        .needsOlderMacOS(upTo: UpdateMacOS("26.4")), .needsOlderMacOS(upTo: nil), .needsAppleSilicon, .notSaid,
    ])
    func `what stands in the way reads back as it was kept`(obstacle: UpdateObstacle) throws {
        let data = try JSONEncoder().encode(obstacle)
        #expect(try JSONDecoder().decode(UpdateObstacle.self, from: data) == obstacle)
    }

    /// What is kept is a file, which any program of the person's can write.
    @Test(arguments: [
        #"{"needsNewerMacOS":{"from":"27 and more"}}"#, #"{"needsNewerMacOS":{"from":27}}"#, #"{"another":{}}"#, "{}",
    ])
    func `one of another shape is refused`(json: String) {
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(UpdateObstacle.self, from: Data(json.utf8))
        }
    }
}
