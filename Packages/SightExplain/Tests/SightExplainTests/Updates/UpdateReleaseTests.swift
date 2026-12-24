// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
import Testing

/// A version and a build number come from a file anyone can edit or from the network, so only their exact shape counts.
struct UpdateReleaseTests {
    @Test(arguments: ["0.0.1", "1.0.0", "1.0.1", "10.20.30", "9999.9999.9999"])
    func `three numbers are a version`(text: String) {
        #expect(UpdateVersion(text)?.text == text)
    }

    @Test(arguments: [
        "", "1", "1.0", "1.0.0.0", "1..0", ".1.0", "1.0.", "01.0.0", "1.00.0", "1.0.00", "10000.0.0", "v1.0.0",
        "1.0.0-rc.1", "1.0.0 ", " 1.0.0", "1.0.0\n", "1.0.x", "+1.0.0", "-1.0.0", "1,0,0", "1.0.0\u{202E}",
        "1.0.\u{200B}0", "1.0.0\u{301}", "\u{FF11}.0.0", "\u{0661}.0.0", "$(MARKETING_VERSION)",
    ])
    func `anything else is not a version`(text: String) {
        #expect(UpdateVersion(text) == nil)
    }

    @Test(arguments: [("1", 1), ("42", 42), ("999999999", 999_999_999)])
    func `a whole number from one up is a build number`(text: String, build: Int) {
        let release = UpdateRelease(version: "1.0.0", build: text)
        #expect(release?.build == build)
        #expect(release?.version.text == "1.0.0")
    }

    @Test(arguments: ["", "0", "01", "1.2", "-1", "+1", " 1", "1\n", "1000000000", "abc", "\u{FF11}", "1\u{202E}"])
    func `a build number of another shape gives no release`(text: String) {
        #expect(UpdateRelease(version: "1.0.0", build: text) == nil)
    }

    @Test func `a version of another shape gives no release, and neither does a missing part`() {
        #expect(UpdateRelease(version: "1.0", build: "1") == nil)
        #expect(UpdateRelease(version: nil, build: "1") == nil)
        #expect(UpdateRelease(version: "1.0.0", build: nil) == nil)
    }

    /// The build number is what the update library compares, so nothing here may compare anything else.
    @Test func `the build number alone says which release is newer`() throws {
        let first = try #require(UpdateRelease(version: "1.0.0", build: "3"))
        let again = try #require(UpdateRelease(version: "1.0.0", build: "4"))
        let lower = try #require(UpdateRelease(version: "0.9.0", build: "5"))
        #expect(again.isNewer(than: first))
        #expect(lower.isNewer(than: again))
        #expect(!first.isNewer(than: first))
        #expect(!first.isNewer(than: again))
    }

    // MARK: - Kept and read again

    @Test func `a release reads back as it was kept`() throws {
        let release = try #require(UpdateRelease(version: "1.0.1", build: "7"))
        let data = try JSONEncoder().encode(release)
        #expect(try JSONDecoder().decode(UpdateRelease.self, from: data) == release)
    }

    /// What is kept is a file too, so it is read with the same care.
    @Test(arguments: [
        #"{"version":"1.0","build":7}"#, #"{"version":"1.0.1\u202e","build":7}"#, #"{"version":"1.0.1","build":0}"#,
        #"{"version":"1.0.1","build":-7}"#, #"{"version":"1.0.1","build":1000000000}"#, #"{"version":"1.0.1"}"#,
        #"{"build":7}"#, #"{"version":"1.0.1","build":"7"}"#,
    ])
    func `a kept release of another shape is refused`(json: String) {
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(UpdateRelease.self, from: Data(json.utf8))
        }
    }
}
