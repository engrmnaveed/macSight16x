// SPDX-License-Identifier: Apache-2.0

/// A source of connections: the sampling provider, the content filter's client, or demo fixtures.
///
/// Everything above the seam reads connections through this protocol and does not know which provider is
/// running. An actor, a class fed by callbacks from another process, and a plain value can all conform.
public protocol ConnectionProvider: Sendable {
    /// What this provider can tell right now. It can be less than the provider's planned table.
    func capabilities() async -> ProviderCapabilities

    /// A new stream of what the provider sees. It starts with every connection the provider knows to be
    /// open, then reports changes. It does not fail: a provider that cannot observe reports a gap.
    func events() -> AsyncStream<ConnectionEvent>

    /// Tells the provider what matters most right now. A provider that is told about every connection as it
    /// happens can ignore it.
    func setAttention(_ attention: Attention) async
}
