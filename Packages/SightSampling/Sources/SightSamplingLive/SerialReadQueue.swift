// SPDX-License-Identifier: Apache-2.0

import Dispatch
import SightCore
import SightSampling

/// The sampling provider's read queue on this Mac: one serial queue of its own, so a look's reads, which block on
/// system calls for a few milliseconds, run off the provider's actor and off the shared cooperative pool.
public final class SerialReadQueue: SamplingReadQueue {
    private let queue = DispatchQueue(label: SightProduct.bundleIdentifierPrefix + ".sampling.reads", qos: .utility)

    /// Makes a queue.
    public init() {}

    public func perform<Value: Sendable>(_ work: @escaping @Sendable () -> Value) async -> Value {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: work())
            }
        }
    }
}
