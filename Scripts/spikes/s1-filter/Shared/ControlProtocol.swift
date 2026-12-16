// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The calls the host makes to the filter over XPC. Every call names the protocol's version, and the filter answers
/// a call of any other version with nothing (`ControlProtocol.accepts`). Every value the host sends is a number, a
/// Boolean or one of the fixed names of an enumeration, which the filter looks up and never keeps as text.
@objc protocol S1FilterControl {
    /// The filter's snapshot, as `FilterSnapshot` in JSON, or `nil`.
    func snapshot(version: Int, reply: @escaping @Sendable (Data?) -> Void)
    /// Sets the filter's counts back to zero.
    func resetCounters(version: Int, reply: @escaping @Sendable (Bool) -> Void)
    /// Marks the scenario that is running, by its fixed name. A name that is not one of `Scenario`'s is refused.
    func mark(version: Int, scenario: String, reply: @escaping @Sendable (Bool) -> Void)
    /// Sets a data mode for ten minutes, by the fixed names of a `DataMode` and a `DataScope`; `off` ends one now. A
    /// name that is not one of theirs is refused.
    func setMode(version: Int, mode: String, scope: String, reply: @escaping @Sendable (Bool) -> Void)
    /// Applies the filter's settings again, with the loopback rules (`on` true) or without them (question 11). The
    /// reply says whether the system took them.
    func setLoopbackRules(version: Int, on enabled: Bool, reply: @escaping @Sendable (Bool) -> Void)
}

/// Fixed values of the XPC protocol between the host and the filter.
enum ControlProtocol {
    /// 2: the data modes (`setMode`) and the loopback rules (`setLoopbackRules`). A call of version 1, or of any other
    /// version, is refused.
    static let version = 2
    /// The largest snapshot the host reads, in bytes.
    static let snapshotLimit = 4 << 20

    /// Whether the filter answers a call of `version`: only of the protocol's own.
    static func accepts(_ version: Int) -> Bool {
        version == Self.version
    }
}
