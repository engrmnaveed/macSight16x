// SPDX-License-Identifier: Apache-2.0

/// A source of processes: the sampling scanner, Endpoint Security later, or demo fixtures.
///
/// Everything above the seam reads processes through this protocol and does not know which provider is
/// running. An actor, a class fed by callbacks from another process, and a plain value can all conform.
public protocol ProcessProvider: Sendable {
    /// What this provider can tell right now. It can be less than the provider's planned table.
    func capabilities() async -> ProcessCapabilities

    /// A new stream of what the provider sees. It starts with every process the provider knows to be
    /// running, then reports changes. It does not fail: a provider that cannot observe reports a gap.
    func events() -> AsyncStream<ProcessEvent>
}
