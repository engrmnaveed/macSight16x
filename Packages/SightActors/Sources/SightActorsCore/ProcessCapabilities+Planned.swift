// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The capabilities table of each planned process provider (architecture §16.4).
///
/// A running provider reports its own capabilities, which can be less than its table here. Endpoint
/// Security gets a table when its spike has measured one.
public extension ProcessCapabilities {
    /// The sampling scanner: a list of every process at an interval, with fork events for watched ones.
    ///
    /// Measured in spike S7 (`docs/engineering/spikes/S7-no-entitlement.md` §4.4 and §4.9).
    static let sampling = ProcessCapabilities(
        provider: .sampling,
        sameUser: ProcessCoverage(
            // A process that starts and exits between two looks is missed, unless its parent is watched.
            existence: .sampled,
            startAndExit: .sampled,
            parent: .exact,
            owner: .exact,
            executable: .exact,
            signingIdentity: .exact,
            workingDirectory: .exact,
            // The only call that reports it is undocumented and is not used (decision #15).
            responsibleProcess: .unavailable
        ),
        otherAccounts: ProcessCoverage(
            existence: .sampled,
            startAndExit: .sampled,
            parent: .exact,
            owner: .exact,
            executable: .exact,
            signingIdentity: .exact,
            // Refused for processes of root, system accounts and other people (S7 §4.9).
            workingDirectory: .unavailable,
            responsibleProcess: .unavailable
        ),
        // The background rate. The scanner reports its own rate while someone is watching.
        interval: .seconds(5),
        // Counted at each look, so not known before the first.
        processesOverLimit: .unknown(.notReported)
    )

    /// Demo mode: fixtures that know every fact about every process.
    static let demo = ProcessCapabilities(
        provider: .demo,
        sameUser: .everythingExact,
        otherAccounts: .everythingExact,
        interval: nil,
        // The sample day has a dozen processes.
        processesOverLimit: .known(0)
    )

    /// The planned table of a provider.
    static func planned(for provider: ProcessProviderID) -> ProcessCapabilities {
        switch provider {
        case .sampling: sampling
        case .demo: demo
        }
    }
}

private extension ProcessCoverage {
    static let everythingExact = ProcessCoverage(
        existence: .exact,
        startAndExit: .exact,
        parent: .exact,
        owner: .exact,
        executable: .exact,
        signingIdentity: .exact,
        workingDirectory: .exact,
        responsibleProcess: .exact
    )
}
