// SPDX-License-Identifier: Apache-2.0

import SightVitals

/// Names shared by the stand-in sources. None of the stand-ins reads anything from the system.
enum StandIn {
    static let value: MetricName = "standin.value"
    static let other: MetricName = "standin.other"
    static let metric = MetricID(value)

    static func coverage(_ rule: SamplingRule = .standard) -> SourceCapabilities {
        SourceCapabilities(coverage: [value: .exact], rule: rule)
    }
}
