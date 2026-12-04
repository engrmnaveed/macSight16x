// SPDX-License-Identifier: Apache-2.0

import Foundation
import IOKit.ps

/// Reads the system's power sources through the documented IOKit power sources interface (`IOKit/ps/IOPowerSources.h`).
///
/// Each call asks the power management daemon, so it can wait on another process: both sources call it through
/// `PowerSourcesRead`, off the shared cooperative pool. Only documented keys are read, one at a time, so no serial
/// number is ever copied out.
enum PowerSourcesReader {
    /// Reads every power source, the adapter and Low Power Mode once, or returns `nil` when the system gave no power
    /// source information at all.
    static func read() -> PowerSourcesSnapshot? {
        // A Copy function: the caller owns the result, so it is taken retained and released by Swift.
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return nil }
        return withExtendedLifetime(blob) {
            // Also a Copy function. A missing list is read as an empty one: the system answered, with no sources.
            let handles = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as [AnyObject]? ?? []
            let sources = handles.compactMap { handle -> PowerSourceDescription? in
                // A Get function: the dictionary belongs to the blob, which is kept alive around this closure, so it
                // is taken unretained. `as NSDictionary` is toll-free and copies nothing.
                guard let description = IOPSGetPowerSourceDescription(blob, handle)?.takeUnretainedValue() else {
                    return nil
                }
                let values = description as NSDictionary
                return PowerSourceDescription(PowerSourceValues { values[$0] })
            }
            // A Get function: the string belongs to the blob.
            let supply = IOPSGetProvidingPowerSourceType(blob)?.takeUnretainedValue() as String?
            return PowerSourcesSnapshot(
                sources: sources,
                supply: supply.flatMap(Self.supply(of:)),
                adapter: readAdapter(),
                isLowPowerModeEnabled: ProcessInfo.processInfo.isLowPowerModeEnabled
            )
        }
    }

    /// The connected adapter's documented keys, or `nil` when no adapter is connected.
    private static func readAdapter() -> PowerAdapterFacts? {
        // A Copy function: owned by the caller, taken retained.
        guard let details = IOPSCopyExternalPowerAdapterDetails()?.takeRetainedValue() else { return nil }
        let values = details as NSDictionary
        return PowerAdapterFacts(PowerSourceValues { values[$0] })
    }

    /// The supply named by `IOPSGetProvidingPowerSourceType`, or `nil` for a name the header does not list.
    static func supply(of providing: String) -> PowerSupply? {
        switch providing {
        case kIOPMBatteryPowerKey: .battery
        case kIOPMACPowerKey: .external
        case kIOPMUPSPowerKey: .ups
        default: nil
        }
    }
}
