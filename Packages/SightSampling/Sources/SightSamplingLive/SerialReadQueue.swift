// SPDX-License-Identifier: Apache-2.0

import Dispatch
import SightCore
import SightSampling

/// The sampling provider's read queue on this Mac: one serial queue of its own, so a look's reads, which block on
/// system calls for a few milliseconds, run off the provider's actor and off the shared cooperative pool.
public final class SerialReadQueue: SamplingReadQueue {
    private let queue: DispatchQueue

    /// Makes a queue of the utility quality of service, a look's (the review of M2-00's fourth part found a higher one
    /// saved no CPU), or of another one with a label of its own.
    public init(qualityOfService: DispatchQoS = .utility, label: String = "reads") {
        queue = DispatchQueue(label: SightProduct.bundleIdentifierPrefix + ".sampling." + label, qos: qualityOfService)
    }

    public func perform<Value: Sendable>(_ work: @escaping @Sendable () -> Value) async -> Value {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: work())
            }
        }
    }
}
