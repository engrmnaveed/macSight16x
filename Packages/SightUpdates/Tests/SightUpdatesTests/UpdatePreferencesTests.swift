// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightUpdates
import Testing

/// What is taken out of the app's preferences before the library reads them. No file is made: the preferences here
/// answer in memory.
@MainActor
struct UpdatePreferencesTests {
    /// Everything another program could put there against what the person was told.
    private static let hostile: [String: Any] = [
        "SUFeedURL": "http://127.0.0.1:9/other.xml", "SUScheduledCheckInterval": 60, "SUSendProfileInfo": true,
        "SUAutomaticallyUpdate": true, "SUSkippedVersion": "4", "SUSkippedMajorVersion": "4",
        "SUSkippedMajorSubreleaseVersion": "4",
    ]

    @Test func `only the person's choice and the library's own records stay`() throws {
        let defaults = try #require(MemoryDefaults(suiteName: "sight-tests.memory"))
        let kept: [String: Any] = [
            UpdatePreferences.isAutomatic: false, "SULastCheckTime": Date.now, "Appearance": "dark",
        ]
        for (key, value) in Self.hostile.merging(kept, uniquingKeysWith: { value, _ in value }) {
            defaults.set(value, forKey: key)
        }
        UpdatePreferences.clean(defaults)
        #expect(Set(defaults.own.keys) == Set(kept.keys))
    }

    /// Values can come from the preferences that every app of this account reads too. They can't be taken away there,
    /// so they are covered, but for the address, which the library never asks the preferences for (`feedURLString`).
    @Test func `a value from further up is covered`() throws {
        let defaults = try #require(MemoryDefaults(suiteName: "sight-tests.memory"))
        defaults.above = Self.hostile
        UpdatePreferences.clean(defaults)
        #expect(defaults.object(forKey: "SUScheduledCheckInterval") as? Int == 86400)
        #expect(defaults.object(forKey: "SUSendProfileInfo") as? Bool == false)
        #expect(defaults.object(forKey: "SUAutomaticallyUpdate") as? Bool == false)
        // And once nothing is there any more, neither is ours.
        defaults.above = [:]
        UpdatePreferences.clean(defaults)
        #expect(defaults.own.isEmpty)
    }
}

/// Preferences with nothing behind them, and with values from further up that show through.
final class MemoryDefaults: UserDefaults {
    /// Safe without a lock: one test makes it and uses it, on the main actor alone.
    private(set) nonisolated(unsafe) var own: [String: Any] = [:]
    /// The same.
    nonisolated(unsafe) var above: [String: Any] = [:]

    override func object(forKey defaultName: String) -> Any? {
        own[defaultName] ?? above[defaultName]
    }

    override func set(_ value: Any?, forKey defaultName: String) {
        own[defaultName] = value
    }

    override func removeObject(forKey defaultName: String) {
        own[defaultName] = nil
    }
}
