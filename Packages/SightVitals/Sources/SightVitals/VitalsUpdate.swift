// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Something the sampler recorded, as it happened.
public enum VitalsUpdate: Sendable, Equatable {
    /// A source was read.
    case sampled(MetricSample)
    /// A source could not be read for a while. The sampler's history merges gaps that follow one another.
    case missed(MetricSourceID, ObservationGap)
    /// What a source can tell changed, or was learned when the sampler started.
    case capabilitiesChanged(MetricSourceID, SourceCapabilities)
    /// A source's facts changed, were first read, were found to be none at the first read, or were forgotten because
    /// it became unavailable. Read them with `VitalsProvider.facts(_:)`.
    case factsChanged(MetricSourceID)
    /// All that was recorded until now was erased. Whoever holds readings or gaps from the updates before this one, or
    /// from the hour, lets go of them.
    case historyErased
}
