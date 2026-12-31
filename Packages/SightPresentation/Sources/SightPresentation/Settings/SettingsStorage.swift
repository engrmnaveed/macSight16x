// SPDX-License-Identifier: Apache-2.0

import Foundation

/// A value of a setting as it is kept: one of the three kinds Sight's settings use.
public enum SettingValue: Sendable, Hashable {
    /// A text.
    case text(String)
    /// A list of texts.
    case texts([String])
    /// A whole number.
    case number(Int)

    /// Reads what the user's defaults hold for a key, or `nil` when it is none of the three kinds. Anyone can edit
    /// the file, so nothing else is guessed from it.
    init?(propertyList: Any?) {
        switch propertyList {
        case let text as String: self = .text(text)
        case let texts as [String]: self = .texts(texts)
        case let number as Int: self = .number(number)
        default: return nil
        }
    }

    /// The value as the user's defaults keep it.
    var propertyList: Any {
        switch self {
        case let .text(text): text
        case let .texts(texts): texts
        case let .number(number): number
        }
    }
}

/// Where the settings are kept: the user's defaults in the app, memory in a test. Demo mode has none.
@MainActor
public protocol SettingsStorage: AnyObject {
    /// The value kept for a key, or `nil` when there is none, or none that can be read.
    func setting(forKey key: String) -> SettingValue?

    /// Keeps a value for a key, or takes the key away when there is none.
    func keep(_ value: SettingValue?, forKey key: String)
}

/// Shared by all of this run's writers, including update conversations which outlive their service.
public final class ClosingSettings: SettingsStorage {
    private var storage: (any SettingsStorage)?
    private var writing = 0

    public init(_ storage: any SettingsStorage) {
        self.storage = storage
    }

    public func setting(forKey key: String) -> SettingValue? {
        storage?.setting(forKey: key)
    }

    public func keep(_ value: SettingValue?, forKey key: String) {
        writing += 1
        defer { writing -= 1 }
        storage?.keep(value, forKey: key)
    }

    public func close() {
        storage = nil
    }

    public var canRemove: Bool {
        storage == nil && writing == 0
    }
}

extension UserDefaults: SettingsStorage {
    /// The value kept for a key, read from the user's defaults.
    public func setting(forKey key: String) -> SettingValue? {
        SettingValue(propertyList: object(forKey: key))
    }

    /// Keeps a value for a key in the user's defaults, or takes the key away.
    public func keep(_ value: SettingValue?, forKey key: String) {
        if let value {
            set(value.propertyList, forKey: key)
        } else {
            removeObject(forKey: key)
        }
    }
}
