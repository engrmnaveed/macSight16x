// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import SwiftUI
import Testing

/// The network, disk and battery dropdowns updated in place draw as ones drawn afresh, as the first two do: the
/// address, the volumes, the rates and the battery's rows through every state they have, a volume that comes and one
/// that goes, a row that comes and one that goes, and the theme and Increase Contrast, some with nothing else changing.
extension DropdownUpdateTests {
    /// The live network dropdown at a second, its rates in a state.
    static func network(
        at second: Int,
        _ state: State,
        isOffline: Bool = false,
        ports: Observed<[NetworkDropdown.Port]> = NetworkDropdownSamples.ports
    ) -> MetricDropdown {
        let model = LiveDropdown.network(at: second)
        return .network(NetworkDropdown(
            received: metric(model.received, state, at: model.now),
            sent: metric(model.sent, state, at: model.now),
            isOffline: isOffline,
            ports: ports,
            now: model.now
        ))
    }

    /// The live disk dropdown at a second, its rates and its volumes' space in a state, with some of its volumes.
    static func disk(
        at second: Int,
        _ state: State,
        volumes keep: Int? = 2,
        users: Observed<ProcessList>? = nil
    ) -> MetricDropdown {
        let model = LiveDropdown.disk(at: second)
        let volumes = model.volumes.map { volumes in
            volumes.prefix(keep ?? 0).map { volume in
                DiskDropdown.Volume(
                    instance: volume.instance,
                    name: volume.name,
                    isStartup: volume.isStartup,
                    isInternal: volume.isInternal,
                    available: metric(volume.available, state, at: model.now),
                    total: volume.total
                )
            }
        }
        return .disk(DiskDropdown(
            read: metric(model.read, state, at: model.now),
            write: metric(model.write, state, at: model.now),
            volumes: keep == nil ? .unknown(.notReported) : volumes,
            topUsers: users ?? model.topUsers,
            now: model.now
        ))
    }

    /// The live battery dropdown at a second, its charge in a state, with a battery's state, time and condition.
    static func battery(
        at second: Int,
        _ state: State,
        _ battery: BatteryDropdown.State = .onBattery,
        time: Observed<TimeInterval> = .known(BatteryDropdownSamples.timeToEmpty),
        condition: BatteryDropdown.Condition? = nil,
        users: Observed<ProcessList>? = nil
    ) -> MetricDropdown {
        let model = LiveDropdown.battery(at: second)
        return .battery(BatteryDropdown(
            charge: metric(model.charge, state, at: model.now),
            state: battery,
            timeToEmpty: time,
            timeToFull: time,
            condition: condition,
            topUsers: users ?? model.topUsers,
            now: model.now
        ))
    }

    @Test func `the network dropdown updated in place draws as one drawn afresh`() throws {
        let step = { (dropdown: MetricDropdown, scheme: ColorScheme, contrast: Bool) in
            Step(dropdown: dropdown, scheme: scheme, increasedContrast: contrast)
        }
        let long = NetworkDropdownSamples.longest.ports
        try Self.check([
            step(Self.network(at: 0, .value), .dark, false),
            // Only the address changes: another, too long to sit beside its label, none, not read, unavailable.
            step(Self.network(at: 0, .value, ports: long), .dark, false),
            step(Self.network(at: 0, .value, ports: .known([])), .dark, false),
            step(Self.network(at: 0, .value, ports: .unknown(.notReported)), .dark, false),
            step(Self.network(at: 0, .value, ports: .unknown(.notCovered)), .dark, false),
            step(Self.network(at: 0, .value, isOffline: true), .dark, true),
            step(Self.network(at: 1, .noReading, isOffline: true), .light, true),
            step(Self.network(at: 1, .notReadYet), .light, false),
            step(Self.network(at: 1, .unavailable), .light, false),
            step(Self.network(at: 2, .value), .light, false),
            step(Self.network(at: 2, .value), .dark, false),
        ], "network")
    }

    @Test func `the disk dropdown updated in place draws as one drawn afresh`() throws {
        let step = { (dropdown: MetricDropdown, scheme: ColorScheme, contrast: Bool) in
            Step(dropdown: dropdown, scheme: scheme, increasedContrast: contrast)
        }
        try Self.check([
            step(Self.disk(at: 0, .value), .dark, false),
            // A volume goes, all of them, and the list itself, then they come back.
            step(Self.disk(at: 0, .value, volumes: 1), .dark, false),
            step(Self.disk(at: 0, .value, volumes: 0), .dark, false),
            step(Self.disk(at: 0, .value, volumes: nil), .dark, false),
            step(Self.disk(at: 0, .value), .dark, true),
            step(Self.disk(at: 1, .noReading), .light, true),
            step(Self.disk(at: 1, .notReadYet, users: .unknown(.notReported)), .light, false),
            step(Self.disk(at: 1, .unavailable, users: .unknown(.notCovered)), .light, false),
            step(Self.disk(at: 12, .value), .light, false),
            step(Self.disk(at: 12, .value), .dark, false),
        ], "disk")
    }

    @Test func `the battery dropdown updated in place draws as one drawn afresh`() throws {
        let step = { (dropdown: MetricDropdown, scheme: ColorScheme, contrast: Bool) in
            Step(dropdown: dropdown, scheme: scheme, increasedContrast: contrast)
        }
        try Self.check([
            step(Self.battery(at: 0, .value), .dark, false),
            // The adapter goes in: the time is another, still being estimated, then the battery is full and has none.
            step(Self.battery(at: 0, .value, .charging, time: .unknown(.notReported)), .dark, false),
            step(Self.battery(at: 0, .value, .charging, time: .known(2520)), .dark, false),
            step(Self.battery(at: 0, .value, .full), .dark, false),
            step(Self.battery(at: 0, .value, .full, condition: .good), .dark, false),
            step(Self.battery(at: 0, .value, .full, condition: .checkBattery), .dark, true),
            step(Self.battery(at: 1, .noReading, .noReading, condition: .noReading), .light, true),
            step(Self.battery(at: 1, .notReadYet, .notReadYet, users: .unknown(.notReported)), .light, false),
            step(
                Self.battery(at: 1, .unavailable, .unavailable(.notOnThisMac), users: .unknown(.notCovered)),
                .light,
                false
            ),
            step(Self.battery(at: 2, .value), .light, false),
            step(Self.battery(at: 2, .value), .dark, false),
        ], "battery")
    }
}
