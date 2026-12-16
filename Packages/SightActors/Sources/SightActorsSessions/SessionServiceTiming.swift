// SPDX-License-Identifier: Apache-2.0

/// How long the session service waits, on its clock, before it settles a quiet stream or subscribes again.
public struct SessionServiceTiming: Sendable, Hashable {
    /// How long no event must come before the stream counts as quiet and the moment under way is settled. A provider
    /// that looks at intervals hands over a look's events at once, so this only has to outlast the time between two
    /// of them while the app is busy; a settle that comes too early is counted (`SessionCounts.eventsAfterSettle`).
    /// **Verify** on the test Mac, busy, that none is counted.
    public var quietAfter: Duration = .milliseconds(250)

    /// How long to wait after the provider's stream ends before subscribing again.
    public var resubscribeAfter: Duration = .seconds(1)

    /// The starting values.
    public init() {}
}
