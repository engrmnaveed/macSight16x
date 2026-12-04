// SPDX-License-Identifier: Apache-2.0

import IOKit.ps
import SightCore

/// What one power source in the system's list says about itself, from its documented keys only.
///
/// A property is `nil` when the source does not publish its key, or publishes it with the wrong type. Units are the
/// header's: capacities in the source's own units (percent for Apple's batteries), times in minutes, voltage in
/// millivolts, current in milliamperes. There is no serial number: the key is never read.
struct PowerSourceDescription: Sendable, Equatable {
    /// What kind of power source this is.
    enum Kind: Sendable, Equatable {
        /// A battery inside the Mac.
        case internalBattery
        /// An external UPS.
        case ups
        /// A type the header does not document. Neither source reads it.
        case other
    }

    /// Where the power source says its power comes from.
    enum PowerState: Sendable, Equatable {
        /// Connected to external power, not draining its battery.
        case external
        /// Drawing on its battery.
        case battery
        /// Off line, or no longer connected.
        case offLine
    }

    /// What kind of source this is, or `nil` when it does not say. A source that does not say is never guessed at.
    let kind: Kind?
    /// The name the system gave the source. Untrusted: a UPS reports its own name, which can be anything.
    let name: ObservedString?
    let isPresent: Bool?
    let powerState: PowerState?
    let currentCapacity: Int?
    let maxCapacity: Int?
    let designCapacity: Int?
    let nominalCapacity: Int?
    let minutesToEmpty: Int?
    let minutesToFull: Int?
    let isCharging: Bool?
    let isCharged: Bool?
    let millivolts: Int?
    let milliamperes: Int?
    /// The health or condition the source publishes, or `nil` when it publishes neither or a value not in the header.
    let health: BatteryHealth?
    /// Whether the source publishes a health or condition key at all, even with a value not in the header.
    let publishesHealth: Bool

    /// Reads the documented keys of one power source's description.
    init(_ values: PowerSourceValues) {
        kind = values.text(kIOPSTypeKey).map(Self.kind(of:))
        name = values.text(kIOPSNameKey).map(ObservedString.init)
        isPresent = values.boolean(kIOPSIsPresentKey)
        powerState = values.text(kIOPSPowerSourceStateKey).flatMap(Self.powerState(of:))
        currentCapacity = values.integer(kIOPSCurrentCapacityKey)
        maxCapacity = values.integer(kIOPSMaxCapacityKey)
        designCapacity = values.integer(kIOPSDesignCapacityKey)
        nominalCapacity = values.integer(kIOPSNominalCapacityKey)
        minutesToEmpty = values.integer(kIOPSTimeToEmptyKey)
        minutesToFull = values.integer(kIOPSTimeToFullChargeKey)
        isCharging = values.boolean(kIOPSIsChargingKey)
        isCharged = values.boolean(kIOPSIsChargedKey)
        millivolts = values.integer(kIOPSVoltageKey)
        milliamperes = values.integer(kIOPSCurrentKey)
        let condition = values.text(kIOPSBatteryHealthConditionKey)
        let health = values.text(kIOPSBatteryHealthKey)
        self.health = condition.flatMap(Self.condition(of:)) ?? health.flatMap(Self.health(of:))
        publishesHealth = condition != nil || health != nil
    }

    /// The charge as a share from 0 to 1: the current capacity divided by the maximum, as the header suggests. Not
    /// reported when either is missing, the maximum is not above zero, or the share would fall outside 0 to 1: a
    /// charge above the maximum is a fault in the data. Maximum capacity is treated differently (`BatteryReadings`).
    var charge: Observed<Double> {
        guard let currentCapacity, let maxCapacity, maxCapacity > 0, currentCapacity >= 0,
              currentCapacity <= maxCapacity
        else { return .unknown(.notReported) }
        return .known(Double(currentCapacity) / Double(maxCapacity))
    }

    private static func kind(of type: String) -> Kind {
        switch type {
        case kIOPSInternalBatteryType: .internalBattery
        case kIOPSUPSType: .ups
        default: .other
        }
    }

    private static func powerState(of state: String) -> PowerState? {
        switch state {
        case kIOPSACPowerValue: .external
        case kIOPSBatteryPowerValue: .battery
        case kIOPSOffLineValue: .offLine
        default: nil
        }
    }

    private static func health(of value: String) -> BatteryHealth? {
        switch value {
        case kIOPSGoodValue: .good
        case kIOPSFairValue: .fair
        case kIOPSPoorValue: .poor
        default: nil
        }
    }

    private static func condition(of value: String) -> BatteryHealth? {
        switch value {
        case kIOPSCheckBatteryValue: .checkBattery
        case kIOPSPermanentFailureValue: .permanentFailure
        default: nil
        }
    }
}
