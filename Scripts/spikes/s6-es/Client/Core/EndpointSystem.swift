// SPDX-License-Identifier: Apache-2.0

import EndpointSecurity
#if SWIFT_PACKAGE
    @testable import S6Shared
#endif

/// What the client asks of Endpoint Security, and nothing else: the seam between the client's code and the system.
///
/// `Client/System/EndpointSecuritySystem.swift` is the one implementation that calls the system, and the one file in
/// the spike that may name an `es_` function. The tests use a fake, so that nothing in a test makes a client. What the
/// seam cannot say is as deliberate as what it can:
///
/// - A subscription is a list of `EventKind`, whose cases are the seven notifications; the system's event types are
///   made from it in one place (`EventKind.systemEvent`).
/// - There is no call to answer a message, to mute or unmute a process, to invert process or program-path muting, to
///   unmute program paths, to keep a message past its handler, or to set or read how long the system waits.
/// - The handler is handed the message alone, never the client, so no handler can call the system back.
protocol EndpointSystem: Sendable {
    /// A client the system made.
    associatedtype Client: Sendable

    /// Asks for a new client whose messages go to `handler`, and gives back the answer, with the client when it is a
    /// success. The system calls `handler` for one message at a time, in order, on a thread of its own.
    func newClient(
        _ role: ClientRole,
        handler: @escaping @Sendable (UnsafePointer<es_message_t>) -> Void
    ) -> (outcome: NewClientOutcome, client: Client?)

    /// Subscribes the client to the kinds. Whether the system took them.
    func subscribe(_ client: Client, to kinds: [EventKind]) -> Bool

    /// Clears the client's target-path mutes, the default set included. Whether the system did.
    func clearTargetMutes(_ client: Client) -> Bool

    /// Inverts the client's target-path muting, so that it hears only the targets muted from then on.
    func invertTargetMuting(_ client: Client) -> Bool

    /// Adds one target-path mute: a folder (a prefix) or one file (a literal).
    func muteTarget(_ client: Client, _ target: MuteTarget) -> Bool

    /// Ends the client. Never called at the same time as any other call on the same client. Whether the system did.
    func deleteClient(_ client: Client) -> Bool
}

/// Where the report goes. `Client/System/ReportFileWriter.swift` writes it to its file; the tests keep it in memory.
protocol ReportSink: Sendable {
    /// Writes the report's bytes in place of the last report, and says how it went.
    func write(_ bytes: [UInt8]) -> ReportWriteOutcome
}

/// The clocks the client reads.
protocol SpikeClock: Sendable {
    /// Nanoseconds since the Mac started, counting time asleep. The handler reads this one only.
    func continuousNanoseconds() -> UInt64
    /// Milliseconds since 1 January 1970 UTC. Read once a minute for the report, never in a handler.
    func wallMilliseconds() -> Int64
}

/// The client's own use of the Mac, sampled once a minute.
protocol CostSampler: Sendable {
    func sample() -> ClientCostRecord
}
