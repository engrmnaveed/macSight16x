// SPDX-License-Identifier: Apache-2.0

import Foundation

/// How a provider learned that a connection was over.
public struct ConnectionEnd: Sendable, Codable, Hashable {
    /// The moment the connection closed if `isExact`. Otherwise when the provider found it gone, which is
    /// some time after it closed.
    public var time: Date

    /// Whether `time` is the moment the connection closed. False when sampled.
    public var isExact: Bool

    /// Makes an end from a time and whether that time is the moment the connection closed.
    public init(time: Date, isExact: Bool) {
        self.time = time
        self.isExact = isExact
    }
}
