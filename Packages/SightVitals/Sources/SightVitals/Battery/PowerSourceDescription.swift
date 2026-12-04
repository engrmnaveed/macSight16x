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
        /// Any other type, such as an accessory. The header documents only the two above.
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

    let kind: Kind?
    /// The name the system gave the source. Untrusted: an accessory's name can be anything its owner chose.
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
