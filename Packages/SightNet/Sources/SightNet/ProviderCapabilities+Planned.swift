// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The capabilities table of each planned connection provider (architecture §16.4).
///
/// A running provider reports its own capabilities, which can be less than its table here.
public extension ProviderCapabilities {
    /// The sampling provider: a look at the person's own processes every few seconds.
    ///
    /// Measured in spike S7 (`docs/engineering/spikes/S7-no-entitlement.md` §1, §4 and §7).
    static let sampling = ProviderCapabilities(
        provider: .sampling,
        // Every interface that lists sockets per process refuses other accounts' processes (S7 §4.1).
        scope: .sameUser,
        // Counted at each look, so not known before the first. Spike S7 was refused none of the person's own
        // processes on one Mac (§4.1), which is no reason to assume none here.
        unreadableProcesses: .unknown(.notReported),
        connectionsOverLimit: .unknown(.notReported),
        coverage: ConnectionCoverage(
            // A connection shorter than the interval can be missed (S7 §4.4).
            existence: .sampled,
            process: .exact,
            remoteAddress: .exact,
            // Nothing documented returns the name a program asked for (S7 §4.3).
            hostName: .unavailable,
            // Nothing documented counts bytes per connection or per process (S7 §4.2).
            bytes: .unavailable,
            // First and last sightings, not start and end times.
            startAndEnd: .sampled,
            // The socket record does not say which side opened it (S7 §4.1).
            direction: .inferred
        ),
        // No names from any source. DNS lookups are made by a system account, outside the scope (S7 §4.1).
        nameSources: [],
        // The background rate. The provider reports one second while someone is watching (S7 §4.5).
        interval: .seconds(5),
        // Known from its first completed look.
        latestLook: .unknown(.notReported),
        canEnforce: false,
        needsFromPerson: []
    )

    /// The content filter, as planned. Pass whether the build is watch-only: such a build cannot enforce.
    ///
    /// From Apple's SDK headers and documentation (S7 §5). Nothing here is measured yet. Each value marked
    /// "unverified" waits for spike S1 on the test Mac.
    static func contentFilter(watchOnly: Bool) -> ProviderCapabilities {
        ProviderCapabilities(
            provider: .contentFilter,
            scope: .allProcesses,
            // The system tells it about every connection, so it reads no process and has no refusal to count.
            unreadableProcesses: .unknown(.notCovered),
            // Counted once it runs.
            connectionsOverLimit: .unknown(.notReported),
            coverage: ConnectionCoverage(
                // Unverified (S1): whether connections to this Mac itself (loopback) are reported.
                existence: .exact,
                // Unverified (S1): some flows are reported to arrive with no process.
                process: .exact,
                remoteAddress: .exact,
                // Unverified (S1): what share of flows carry a name. A flow without one says `notReported`.
                hostName: .exact,
                // Unverified (S1): whether the reports that carry the counts are always delivered.
                bytes: .exact,
                startAndEnd: .exact,
                direction: .exact
            ),
            // Unverified (S1): DNS answers and the TLS ClientHello as sources of names (architecture §5.2).
            nameSources: [.flow, .dnsAnswer, .tlsClientHello],
            interval: nil,
            // Told of every connection as it happens, it has no looks.
            latestLook: .unknown(.notCovered),
            // A build compiled with SIGHT_WATCH_ONLY cannot hold or stop anything (architecture §5.5).
            canEnforce: !watchOnly,
            needsFromPerson: [.approveSystemExtension, .allowNetworkFilter]
        )
    }

    /// Demo mode: fixtures that stand in for the complete product, so every screen can be built and shown.
    ///
    /// What demo mode holds or stops is fixture data, never a real connection.
    static let demo = ProviderCapabilities(
        provider: .demo,
        scope: .allProcesses,
        // The fixtures read no process.
        unreadableProcesses: .unknown(.notCovered),
        // The sample day never has more than a few connections open at once.
        connectionsOverLimit: .known(0),
        coverage: ConnectionCoverage(
            existence: .exact,
            process: .exact,
            remoteAddress: .exact,
            hostName: .exact,
            bytes: .exact,
            startAndEnd: .exact,
            direction: .exact
        ),
        nameSources: Set(NameSource.allCases),
        interval: nil,
        // Fixtures have exact times, so no looks.
        latestLook: .unknown(.notCovered),
        canEnforce: true,
        needsFromPerson: []
    )

    /// The planned table of a provider. For the content filter this is the complete, enforcing one.
    static func planned(for provider: ConnectionProviderID) -> ProviderCapabilities {
        switch provider {
        case .sampling: sampling
        case .contentFilter: contentFilter(watchOnly: false)
        case .demo: demo
        }
    }
}
