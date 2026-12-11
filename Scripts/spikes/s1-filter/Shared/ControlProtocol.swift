// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The calls the host makes to the filter over XPC. Every call names the protocol's version, and the filter answers
/// a call of any other version with nothing. Data verdict modes (`setMode`) come with part 2 of the spike.
@objc protocol S1FilterControl {
    /// The filter's snapshot, as `FilterSnapshot` in JSON, or `nil`.
    func snapshot(version: Int, reply: @escaping @Sendable (Data?) -> Void)
    /// Sets the filter's counts back to zero.
    func resetCounters(version: Int, reply: @escaping @Sendable (Bool) -> Void)
    /// Marks the scenario that is running, by its fixed name. A name that is not one of `Scenario`'s is refused.
    func mark(version: Int, scenario: String, reply: @escaping @Sendable (Bool) -> Void)
}

/// Fixed values of the XPC protocol between the host and the filter.
enum ControlProtocol {
    static let version = 1
    /// The largest snapshot the host reads, in bytes.
    static let snapshotLimit = 4 << 20
}
