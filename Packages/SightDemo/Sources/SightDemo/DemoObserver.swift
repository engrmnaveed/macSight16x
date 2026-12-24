// SPDX-License-Identifier: Apache-2.0

import SightNet

/// What watches the sample day's connections, which decides what the pages that read the day can say of it.
///
/// The day is the same one: the same programs start and connect at the same times. Only what is known of it differs, so
/// a page can be seen as it is with everything Sight is planned to see, and as it is with the little the sampling
/// provider sees.
public enum DemoObserver: Sendable, Hashable, CaseIterable {
    /// The complete product: every connection as it happens, with its name, its amount and what was decided for it.
    /// The copy guide's day.
    case everything

    /// The sampling provider alone, which looks every few seconds at the person's own processes: addresses with no
    /// name, no amount and no decision, and no connection that came and went between two looks. It sees no file, so no
    /// read of one either.
    case sampler

    /// What it can tell, as the provider it stands for says it (architecture §16.4).
    public var capabilities: ProviderCapabilities {
        switch self {
        case .everything: .demo
        case .sampler: .sampling
        }
    }

    /// Whether it tells of every connection and counts what each carries. Without that nothing tells who is idle
    /// (`AgentsReading.connectionsCountedSince`).
    public var countsData: Bool {
        capabilities.coverage.bytes != .unavailable
    }
}
