// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The Mac's fans and the range each turns in, kept by the sampler.
public struct FanFacts: Sendable, Decodable, Equatable {
    /// One fan.
    public struct Fan: Sendable, Decodable, Equatable {
        /// The fan's number, from 0: the instance of its speed (`FanMetric.speed`). It does not say where the fan is.
        public let index: Int
        /// Its minimum speed as the Mac gives it, in revolutions per minute. A fan can also stop, and its speed is then
        /// zero.
        public let minimum: Observed<Double>
        /// Its maximum speed as the Mac gives it, in revolutions per minute.
        public let maximum: Observed<Double>

        /// Describes a fan.
        public init(index: Int, minimum: Observed<Double>, maximum: Observed<Double>) {
            self.index = index
            self.minimum = minimum
            self.maximum = maximum
        }
    }

    /// The fans, by their numbers.
    public let fans: [Fan]

    /// Makes the facts.
    public init(fans: [Fan]) {
        self.fans = fans
    }
}

extension FanFacts: VitalsFacts {
    /// The fan source.
    public static var source: MetricSourceID {
        FanMetric.source
    }
}
