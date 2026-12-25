// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightPresentation
import SightUI
import Testing

/// Settings kept in memory, which record every read and every change. No test makes a preferences file.
@MainActor
final class ScriptedStorage: SettingsStorage {
    /// One change: the key, and the value kept, or `nil` for a key that was taken away.
    struct Change: Equatable {
        let key: String
        let value: SettingValue?
    }

    private(set) var values: [String: SettingValue]
    private(set) var reads: [String] = []
    private(set) var changes: [Change] = []

    init(_ values: [String: SettingValue] = [:]) {
        self.values = values
    }

    func setting(forKey key: String) -> SettingValue? {
        reads.append(key)
        return values[key]
    }

    func keep(_ value: SettingValue?, forKey key: String) {
        changes.append(Change(key: key, value: value))
        values[key] = value
    }
}

/// Where each choice of the Settings window is kept, and what it is when nothing is (docs/engineering/views.md §17.1).
@Suite(.hangCeiling)
@MainActor
struct AppSettingsTests {
    // MARK: What is read

    /// An uninstall removes what stands under these names, and a name is never changed once a version is out.
    @Test func `the keys are these four, and no other is read`() {
        #expect(AppSettings.Key.allCases.map(\.rawValue) == [
            "Appearance", "Meter.order", "Meter.hidden", "Meter.interval",
        ])
        let storage = ScriptedStorage()
        _ = AppSettings(storage: storage)
        #expect(storage.reads.sorted() == AppSettings.Key.allCases.map(\.rawValue).sorted())
    }

    @Test func `with nothing kept, every choice is at its default, and nothing is written`() {
        let storage = ScriptedStorage()
        let settings = AppSettings(storage: storage)
        #expect(settings.appearance == .system)
        #expect(settings.meter == .standard)
        #expect(settings.meterPace == .everySecond)
        #expect(storage.changes.isEmpty)
    }

    @Test func `what is kept is read`() {
        let settings = AppSettings(storage: ScriptedStorage([
            "Appearance": .text("dark"),
            "Meter.order": .texts(["agents", "cpu", "memory", "network"]),
            "Meter.hidden": .texts(["memory", "network"]),
            "Meter.interval": .number(5),
        ]))
        #expect(settings.appearance == .dark)
        #expect(settings.meter.order == [.agents, .cpu, .memory, .network])
        #expect(settings.meter.shown == [.agents, .cpu])
        #expect(settings.meterPace == .everyFiveSeconds)
    }

    /// The file can be edited by hand, and a later version may write what this one does not know.
    @Test(arguments: [
        ("Appearance", SettingValue.text("sepia")), ("Appearance", .text("")), ("Appearance", .text("Dark")),
        ("Appearance", .number(1)), ("Appearance", .texts(["dark"])),
        ("Meter.order", .text("agents")), ("Meter.order", .number(3)), ("Meter.order", .texts([])),
        ("Meter.order", .texts(["disk", "battery"])),
        ("Meter.hidden", .text("cpu")), ("Meter.hidden", .number(0)), ("Meter.hidden", .texts(["disk"])),
        ("Meter.hidden", .texts(["cpu", "memory", "network", "agents"])),
        ("Meter.interval", .number(0)), ("Meter.interval", .number(2)), ("Meter.interval", .number(-5)),
        ("Meter.interval", .number(.max)), ("Meter.interval", .text("5")),
    ])
    func `a value that cannot be read counts as the default, and is left as it is`(key: String, value: SettingValue) {
        let storage = ScriptedStorage([key: value])
        let settings = AppSettings(storage: storage)
        #expect(settings.appearance == .system)
        #expect(settings.meter == .standard)
        #expect(settings.meterPace == .everySecond)
        #expect(storage.changes.isEmpty)
    }

    @Test func `the rows that can be read count, and the others do not`() {
        let settings = AppSettings(storage: ScriptedStorage([
            "Meter.order": .texts(["disk", "network", "network", "cpu"]),
            "Meter.hidden": .texts(["battery", "cpu"]),
        ]))
        #expect(settings.meter == MeterArrangement(order: [.network, .cpu, .memory, .agents], hidden: [.cpu]))
    }

    /// A build that cannot light the agents' row reads what one that can has kept, and the other way round.
    @Test func `the rows a build can light are given to the choices, and a row it cannot light keeps its place`() {
        let three: Set<MeterRow> = [.cpu, .memory, .network]
        let storage = ScriptedStorage(["Meter.order": .texts(["agents", "network", "cpu", "memory"])])
        let settings = AppSettings(storage: storage, meterRows: three)
        #expect(settings.meter.listed == [.network, .cpu, .memory])
        settings.meter.move(.memory, .higher)
        #expect(storage.values["Meter.order"] == .texts(["agents", "network", "memory", "cpu"]))
        #expect(AppSettings(storage: storage).meter.listed == [.agents, .network, .memory, .cpu])

        let agentsOnly = ScriptedStorage(["Meter.hidden": .texts(["cpu", "memory", "network"])])
        #expect(AppSettings(storage: agentsOnly, meterRows: three).meter.hidden.isEmpty)
        #expect(agentsOnly.changes.isEmpty)
    }

    // MARK: What is written

    @Test func `a change is written at once, and only that one`() {
        let storage = ScriptedStorage()
        let settings = AppSettings(storage: storage)
        settings.appearance = .light
        settings.meterPace = .everyFiveSeconds
        settings.meter.move(.agents, to: 0)
        settings.meter.setShown(false, for: .network)
        settings.meter.setShown(false, for: .cpu)
        #expect(storage.changes == [
            .init(key: "Appearance", value: .text("light")),
            .init(key: "Meter.interval", value: .number(5)),
            .init(key: "Meter.order", value: .texts(["agents", "cpu", "memory", "network"])),
            .init(key: "Meter.hidden", value: .texts(["network"])),
            .init(key: "Meter.hidden", value: .texts(["cpu", "network"])),
        ])
    }

    @Test func `a choice back at its default leaves nothing behind`() {
        let storage = ScriptedStorage()
        let settings = AppSettings(storage: storage)
        settings.appearance = .dark
        settings.meterPace = .everyFiveSeconds
        settings.meter = MeterArrangement(order: [.memory], hidden: [.cpu])
        #expect(storage.values.count == 4)
        settings.appearance = .system
        settings.meterPace = .everySecond
        settings.meter = .standard
        #expect(storage.values.isEmpty)
    }

    /// A choice made again is no change: the switch or the segment was pressed where it already was.
    @Test func `the same choice again writes nothing`() {
        let storage = ScriptedStorage(["Appearance": .text("dark"), "Meter.interval": .number(5)])
        let settings = AppSettings(storage: storage)
        settings.appearance = .dark
        settings.meterPace = .everyFiveSeconds
        settings.meter = .standard
        settings.meter.move(.cpu, .higher)
        #expect(storage.changes.isEmpty)
    }

    @Test func `every choice is read back as it was made`() {
        for order in Self.orders {
            for hidden in Self.hiddenSets {
                let storage = ScriptedStorage()
                let arrangement = MeterArrangement(order: order, hidden: hidden)
                AppSettings(storage: storage).meter = arrangement
                #expect(AppSettings(storage: storage).meter == arrangement)
            }
        }
        for appearance in AppearanceChoice.allCases {
            for pace in MeterPace.allCases {
                let storage = ScriptedStorage()
                let settings = AppSettings(storage: storage)
                settings.appearance = appearance
                settings.meterPace = pace
                let again = AppSettings(storage: storage)
                #expect(again.appearance == appearance)
                #expect(again.meterPace == pace)
            }
        }
    }

    // MARK: Demo mode

    @Test func `in demo mode a choice holds for the run, and the next run starts at the defaults`() {
        let settings = AppSettings(storage: nil)
        #expect(settings.appearance == .system)
        settings.appearance = .dark
        settings.meterPace = .everyFiveSeconds
        settings.meter.setShown(false, for: .cpu)
        #expect(settings.appearance == .dark)
        #expect(settings.meterPace == .everyFiveSeconds)
        #expect(settings.meter.shown == [.memory, .network, .agents])
        let next = AppSettings(storage: nil)
        #expect(next.appearance == .system)
        #expect(next.meterPace == .everySecond)
        #expect(next.meter == .standard)
    }

    // MARK: Every arrangement

    static let orders: [[MeterRow]] = permutations(of: MeterRow.allCases)

    /// Every set of rows that can be off: all but the whole.
    static let hiddenSets: [Set<MeterRow>] = (0 ..< (1 << MeterRow.allCases.count) - 1).map { bits in
        Set(MeterRow.allCases.enumerated().filter { bits & (1 << $0.offset) != 0 }.map(\.element))
    }

    static func permutations(of rows: [MeterRow]) -> [[MeterRow]] {
        guard rows.count > 1 else { return [rows] }
        return rows.flatMap { first in
            permutations(of: rows.filter { $0 != first }).map { [first] + $0 }
        }
    }
}
