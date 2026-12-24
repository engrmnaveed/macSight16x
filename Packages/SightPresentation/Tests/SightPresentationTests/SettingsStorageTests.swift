// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightPresentation
import Testing

/// What a value in the user's defaults is read as. The values are made here: nothing is written to any defaults, since
/// that would leave a preferences file behind, even for a suite of a test's own.
struct SettingsStorageTests {
    @Test func `a text, a list of texts and a whole number are read`() {
        #expect(SettingValue(propertyList: "dark") == .text("dark"))
        #expect(SettingValue(propertyList: ["cpu", "agents"]) == .texts(["cpu", "agents"]))
        #expect(SettingValue(propertyList: [String]()) == .texts([]))
        #expect(SettingValue(propertyList: 5) == .number(5))
        #expect(SettingValue(propertyList: NSNumber(value: 5)) == .number(5))
        #expect(SettingValue(propertyList: "5" as NSString) == .text("5"))
        #expect(SettingValue(propertyList: ["cpu"] as NSArray) == .texts(["cpu"]))
    }

    @Test func `anything else is not a value of a setting`() {
        #expect(SettingValue(propertyList: nil) == nil)
        #expect(SettingValue(propertyList: 1.5) == nil)
        #expect(SettingValue(propertyList: Date(timeIntervalSince1970: 0)) == nil)
        #expect(SettingValue(propertyList: Data([1])) == nil)
        #expect(SettingValue(propertyList: ["cpu", 1] as [Any]) == nil)
        #expect(SettingValue(propertyList: ["cpu": 1]) == nil)
    }

    @Test func `what is written is read back the same`() {
        let values: [SettingValue] = [.text("light"), .text(""), .texts(["network", "cpu"]), .texts([]), .number(5)]
        for value in values {
            #expect(SettingValue(propertyList: value.propertyList) == value)
        }
    }

    /// The read goes through the real type: a volatile domain, which is in memory only.
    @MainActor
    @Test func `the user's defaults answer with a value, or with none`() throws {
        let defaults = try #require(UserDefaults(suiteName: "SettingsStorageTests.\(UUID().uuidString)"))
        let key = "SettingsStorageTests.\(UUID().uuidString)"
        #expect(defaults.setting(forKey: key) == nil)
        defaults.register(defaults: [key: ["memory"]])
        #expect(defaults.setting(forKey: key) == .texts(["memory"]))
    }
}
