// SPDX-License-Identifier: Apache-2.0

import Observation
import SightUI

/// What a person chose in the Settings window, kept between runs (E1, E2; docs/engineering/views.md §17.1).
///
/// The app makes one at launch. A change is written at once, and nothing is written at any other time: not when the
/// window closes and not at a quit, so nothing puts a setting back after an uninstall has cleared them. A choice at
/// its default is not kept, and a value that cannot be read counts as the default and is left as it is.
///
/// Opening at login is not here: macOS keeps it (`LoginItemModel`). Demo mode has no storage, so it reads and writes
/// no setting and a choice holds until the app quits.
@MainActor
@Observable
public final class AppSettings {
    /// The names the settings are kept under, all of them. A name never changes once a version that writes it is out.
    public enum Key: String, Sendable, CaseIterable {
        /// The windows' appearance: `AppearanceChoice`.
        case appearance = "Appearance"
        /// The meter's rows from the top, the ones that are off too: names of `MeterRow`.
        case meterOrder = "Meter.order"
        /// The meter's rows that are off: names of `MeterRow`.
        case meterHidden = "Meter.hidden"
        /// The seconds between two changes of the meter: `MeterPace`.
        case meterInterval = "Meter.interval"
    }

    /// The appearance of Sight's windows.
    public var appearance: AppearanceChoice {
        didSet {
            guard appearance != oldValue else { return }
            keep(.text(appearance.rawValue), for: .appearance, unless: appearance == .system)
        }
    }

    /// The meter's rows: their order, and which are off.
    public var meter: MeterArrangement {
        didSet {
            let standard = MeterArrangement.standard
            if meter.order != oldValue.order {
                keep(.texts(meter.order.map(\.rawValue)), for: .meterOrder, unless: meter.order == standard.order)
            }
            if meter.hidden != oldValue.hidden {
                let names = MeterRow.allCases.filter { meter.hidden.contains($0) }.map(\.rawValue)
                keep(.texts(names), for: .meterHidden, unless: meter.hidden == standard.hidden)
            }
        }
    }

    /// How often the meter changes.
    public var meterPace: MeterPace {
        didSet {
            guard meterPace != oldValue else { return }
            keep(.number(meterPace.rawValue), for: .meterInterval, unless: meterPace == .everySecond)
        }
    }

    @ObservationIgnored private let storage: (any SettingsStorage)?

    /// Reads the settings from where they are kept, or starts at the defaults and keeps nothing when that is `nil`,
    /// as in demo mode. `meterRows` are the meter's rows this build can light, the only ones a person arranges; the
    /// app gives `MeterSources.rows`.
    public init(storage: (any SettingsStorage)?, meterRows: Set<MeterRow> = Set(MeterRow.allCases)) {
        self.storage = storage
        appearance = Self.text(.appearance, in: storage).flatMap(AppearanceChoice.init(rawValue:)) ?? .system
        meter = MeterArrangement(
            order: Self.rows(.meterOrder, in: storage),
            hidden: Set(Self.rows(.meterHidden, in: storage)),
            offering: meterRows
        )
        meterPace = Self.number(.meterInterval, in: storage).flatMap(MeterPace.init(rawValue:)) ?? .everySecond
    }

    // MARK: Keeping

    /// Keeps a value, or takes its key away when the choice is at its default.
    private func keep(_ value: SettingValue, for key: Key, unless isDefault: Bool) {
        storage?.keep(isDefault ? nil : value, forKey: key.rawValue)
    }

    private static func text(_ key: Key, in storage: (any SettingsStorage)?) -> String? {
        guard case let .text(text) = storage?.setting(forKey: key.rawValue) else { return nil }
        return text
    }

    private static func number(_ key: Key, in storage: (any SettingsStorage)?) -> Int? {
        guard case let .number(number) = storage?.setting(forKey: key.rawValue) else { return nil }
        return number
    }

    /// The rows a list names. A name that is no row of this version is left out.
    private static func rows(_ key: Key, in storage: (any SettingsStorage)?) -> [MeterRow] {
        guard case let .texts(names) = storage?.setting(forKey: key.rawValue) else { return [] }
        return names.compactMap(MeterRow.init(rawValue:))
    }
}
