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
