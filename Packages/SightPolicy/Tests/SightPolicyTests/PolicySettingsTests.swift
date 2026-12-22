// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightPolicy
import Testing

/// Settings refuse values that cannot be right where they are made, and so when they are decoded.
@Suite("Policy settings")
struct PolicySettingsTests {
    static func settings(
        noteFrom: Int16 = 3,
        holdFrom: Int16 = 6,
        timeout: UInt16 = 30,
        cap: UInt16 = 60
    ) throws(ModelRefusal) -> PolicySettings {
        try PolicySettings(
            noteFrom: noteFrom,
            holdFrom: holdFrom,
            holdTimeoutSeconds: timeout,
            holdCapSeconds: cap,
            agentTimeout: .stop,
            appTimeout: .pass
        )
    }

    @Test func `the standard settings are the documented starting values`() throws {
        #expect(try Self.settings() == .standard)
        let settings = PolicySettings.standard
        #expect(settings.noteFrom == 3)
        #expect(settings.holdFrom == 6)
        #expect(settings.holdTimeoutSeconds == 30)
        #expect(settings.holdCapSeconds == 60)
        #expect(settings.agentTimeout == .stop)
        #expect(settings.appTimeout == .pass)
    }

    @Test func `a Note threshold above the Hold threshold is refused, and an equal one is not`() throws {
        // The review's case: Note from 9 and Hold from 1.
        #expect(throws: ModelRefusal.noteAboveHold) { try Self.settings(noteFrom: 9, holdFrom: 1) }
        #expect(throws: ModelRefusal.noteAboveHold) { try Self.settings(noteFrom: 7, holdFrom: 6) }
        #expect(try Self.settings(noteFrom: 6, holdFrom: 6).noteFrom == 6)
    }

    @Test func `a threshold is from 1 to 22, the sum of the points that add`() throws {
        #expect(PolicySettings.thresholds == 1 ... 22)
        for threshold in [Int16.min, -1, 0, 23, .max] {
            #expect(throws: ModelRefusal.thresholdOutOfRange, "Note from \(threshold)") {
                try Self.settings(noteFrom: threshold, holdFrom: 22)
            }
            #expect(throws: ModelRefusal.thresholdOutOfRange, "Hold from \(threshold)") {
                try Self.settings(noteFrom: 1, holdFrom: threshold)
            }
        }
        let widest = try Self.settings(noteFrom: 1, holdFrom: 22)
        #expect(widest.noteFrom == 1 && widest.holdFrom == 22)
        #expect(try Self.settings(noteFrom: 22, holdFrom: 22).noteFrom == 22)
    }

    @Test func `a zero timeout or cap is refused`() throws {
        #expect(throws: ModelRefusal.holdTimeZero) { try Self.settings(timeout: 0) }
        #expect(throws: ModelRefusal.holdTimeZero) { try Self.settings(cap: 0) }
        #expect(try Self.settings(timeout: 1, cap: 1).holdCapSeconds == 1)
    }

    @Test func `a timeout above its cap is refused, and an equal one is not`() throws {
        #expect(throws: ModelRefusal.holdTimeoutAboveCap) { try Self.settings(timeout: 61, cap: 60) }
        #expect(try Self.settings(timeout: 60, cap: 60).holdTimeoutSeconds == 60)
    }

    @Test func `decoding checks settings again`() throws {
        #expect(try Coding.throughJSON(PolicySettings.standard) == .standard)
        let object = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(PolicySettings.standard)) as? [String: Any]
        )
        for (key, value) in [
            ("noteFrom", 9),
            ("noteFrom", 0),
            ("holdFrom", 23),
            ("holdTimeoutSeconds", 0),
            ("holdCapSeconds", 0),
            ("holdTimeoutSeconds", 61),
        ] {
            var changed = object
            changed[key] = value
            let data = try JSONSerialization.data(withJSONObject: changed)
            #expect(throws: (any Error).self, "\(key)") { try JSONDecoder().decode(PolicySettings.self, from: data) }
        }
    }
}
