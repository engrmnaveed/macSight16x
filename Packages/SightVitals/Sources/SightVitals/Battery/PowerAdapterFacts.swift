// SPDX-License-Identifier: Apache-2.0

import IOKit.ps
import SightCore

/// What a connected power adapter reports about itself, from the documented adapter keys. No serial number: that key
/// is never read.
public struct PowerAdapterFacts: Sendable, Codable, Equatable {
    /// The adapter's rated power, in watts: what it can give, not what is drawn.
    public let ratedPower: Observed<Double>
    /// The adapter's rated current, in amperes.
    public let ratedCurrent: Observed<Double>
    /// The adapter's identifier, a number the system assigns to its kind of adapter.
    public let adapterID: Observed<Int>
    /// The adapter's family code.
    public let familyCode: Observed<Int>
    /// The adapter's revision.
    public let revision: Observed<Int>
    /// Where the adapter's power comes from, as the number the system reports.
    public let source: Observed<Int>

    /// Makes the facts of an adapter.
    public init(
        ratedPower: Observed<Double>,
        ratedCurrent: Observed<Double>,
        adapterID: Observed<Int>,
        familyCode: Observed<Int>,
        revision: Observed<Int>,
        source: Observed<Int>
    ) {
        self.ratedPower = ratedPower
        self.ratedCurrent = ratedCurrent
        self.adapterID = adapterID
        self.familyCode = familyCode
        self.revision = revision
        self.source = source
    }

    /// Reads the documented keys of the dictionary `IOPSCopyExternalPowerAdapterDetails` returns. A rating that is
    /// missing, or not above zero, is not reported.
    init(_ values: PowerSourceValues) {
        self.init(
            ratedPower: Self.positive(values.integer(kIOPSPowerAdapterWattsKey), scale: 1),
            ratedCurrent: Self.positive(values.integer(kIOPSPowerAdapterCurrentKey), scale: 1000),
            adapterID: Self.observed(values.integer(kIOPSPowerAdapterIDKey)),
            familyCode: Self.observed(values.integer(kIOPSPowerAdapterFamilyKey)),
            revision: Self.observed(values.integer(kIOPSPowerAdapterRevisionKey)),
            source: Self.observed(values.integer(kIOPSPowerAdapterSourceKey))
        )
    }

    private static func positive(_ value: Int?, scale: Double) -> Observed<Double> {
        guard let value, value > 0 else { return .unknown(.notReported) }
        return .known(Double(value) / scale)
    }

    private static func observed(_ value: Int?) -> Observed<Int> {
        value.map { .known($0) } ?? .unknown(.notReported)
    }
}
