// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The exit of a process, as the pipeline hands it to the store, in store time.
///
/// The store keeps only processes a stored connection names, so the exit of any other process is left out: the pipeline
/// hands an exit no earlier than the connections of that process it is still joining.
public struct FlowProcessExit: Sendable, Hashable {
    /// The process.
    public let process: ProcessKey

    /// The moment it exited if `isExact`; otherwise when it was found gone.
    public let time: Date

    /// Whether `time` is the moment it exited.
    public let isExact: Bool

    /// Makes an exit, or refuses a pid below zero or a time that is not a number.
    public init(process: ProcessKey, time: Date, isExact: Bool) throws(FlowValueRefusal) {
        try FlowPID.check(process)
        try FlowTime.check(time)
        self.process = process
        self.time = time
        self.isExact = isExact
    }
}
