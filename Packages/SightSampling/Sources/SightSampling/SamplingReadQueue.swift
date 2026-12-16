// SPDX-License-Identifier: Apache-2.0

/// The seam on which the sampling provider runs a look's reads: off its own actor and off the shared cooperative
/// pool, since the reads block on system calls for a few milliseconds.
///
/// The live queue is one serial queue of the provider's own (`SerialReadQueue`); tests run the work at once. A look
/// waits for its reads, and only one look is under way at a time, so nothing ever waits behind another caller: a read
/// that never returned would stop the looks, and the stream would say nothing until it did, then send a gap. The
/// provider's status says so meanwhile (`SamplingStatus.overdueSince`): its actor is free while the read waits.
public protocol SamplingReadQueue: Sendable {
    /// Runs `work` on the queue and returns what it returned.
    func perform<Value: Sendable>(_ work: @escaping @Sendable () -> Value) async -> Value
}
