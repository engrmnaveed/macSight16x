// SPDX-License-Identifier: Apache-2.0

import Foundation

/// How a provider learned that a process was gone.
public struct ProcessExit: Sendable, Codable, Hashable {
    /// The moment the process exited if `isExact`. Otherwise when the provider found it gone, which is some
    /// time after it exited.
    public var time: Date

    /// Whether `time` is the moment the process exited. False when sampled.
    public var isExact: Bool

    /// Makes an exit from a time and whether that time is the moment the process exited.
    public init(time: Date, isExact: Bool) {
        self.time = time
        self.isExact = isExact
    }
}
