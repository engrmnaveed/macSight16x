// SPDX-License-Identifier: Apache-2.0

import SightPresentation
@testable import SightUpdates
import Testing

/// What becomes of the app's preferences before the library reads them. No file is made: they are in memory here.
@MainActor
struct UpdatePreferencesTests {
    /// Everything another program could put there against what the person was told.
    private nonisolated static let hostile: [String: SettingValue] = [
        "SUFeedURL": .text("http://127.0.0.1:9/other.xml"), "SUScheduledCheckInterval": .number(60),
        "SUSendProfileInfo": .number(1), "SUAutomaticallyUpdate": .number(1), "SUSkippedVersion": .text("4"),
        "SUSkippedMajorVersion": .text("4"), "SUSkippedMajorSubreleaseVersion": .text("4"),
    ]

    /// What stands in the place of three of them.
    private static let ours: [String: SettingValue] = [
        "SUScheduledCheckInterval": .number(86400), "SUSendProfileInfo": .number(0),
        "SUAutomaticallyUpdate": .number(0),
    ]

    @Test func `the person's choice and the library's own records stay, and nothing else that was written`() {
        let kept: [String: SettingValue] = [
            UpdatePreferences.isAutomatic: .number(0), "SULastCheckTime": .text("a day"), "Appearance": .text("dark"),
        ]
        let storage = MemoryStorage(Self.hostile.merging(kept) { value, _ in value })
        UpdatePreferences.clean(storage)
        #expect(storage.own == kept.merging(Self.ours) { value, _ in value })
    }

    /// Values can come from the preferences that every app of this account reads too, also later, while Sight runs.
    /// They can't be taken away there, so Sight's own always stand before them. The address needs none: the library
    /// never asks the preferences for it (`feedURLString`).
    @Test(arguments: [[:], Self.hostile])
    func `a value from further up never gets through`(before: [String: SettingValue]) {
        let storage = MemoryStorage()
        storage.above = before
        UpdatePreferences.clean(storage)
        storage.above = Self.hostile
        for (key, value) in Self.ours {
            #expect(storage.setting(forKey: key) == value, "\(key)")
        }
        #expect(storage.own == Self.ours)
    }

    // MARK: - The switch

    /// `defaults write` and an argument at the start of the app both leave a text. The library reads one as
    /// Foundation does, and asks by itself or not as it finds: Sight's switch has to say the same.
    @Test(arguments: [
        ("YES", true), ("yes", true), ("true", true), ("1", true), ("Y", true), ("NO", false), ("no", false),
        ("false", false), ("0", false), ("", false), ("off", false),
    ])
    func `a choice that was written as a text is read as the library reads it`(text: String, isOn: Bool) {
        #expect(UpdatePreferences.isOn(.text(text)) == isOn)
    }

    @Test func `a number is a choice too, and nothing else is one`() {
        #expect(UpdatePreferences.isOn(.number(0)) == false)
        #expect(UpdatePreferences.isOn(.number(1)) == true)
        #expect(UpdatePreferences.isOn(.texts(["YES"])) == nil)
        #expect(UpdatePreferences.isOn(nil) == nil)
    }
}

/// Preferences in memory, with values from further up that show through.
final class MemoryStorage: SettingsStorage {
    private(set) var own: [String: SettingValue]
    var above: [String: SettingValue] = [:]

    init(_ own: [String: SettingValue] = [:]) {
        self.own = own
    }

    func setting(forKey key: String) -> SettingValue? {
        own[key] ?? above[key]
    }

    func keep(_ value: SettingValue?, forKey key: String) {
        own[key] = value
    }
}
