// SPDX-License-Identifier: Apache-2.0

/// Why nothing that says where anything connected can be read: the file may still hold where a browser did, which Sight
/// neither keeps nor shows from what is stored (store.md §15.8).
public enum FlowClearing: Sendable, Hashable {
    /// It is being cleared, or is about to be, as after every start until the browsers are named.
    case underWay
    /// It could not be cleared. It is tried again by itself, after a while that grows to an hour.
    case failed(FlowClearingFailure)
}

/// Why something could not be cleared.
public enum FlowClearingFailure: Sendable, Hashable {
    /// The disk has too little room for it. Where that is known, with how many bytes have to be free.
    case noRoom(needed: Int64?)
    /// The database could not be written, or not be read, for another reason.
    case databaseFailed
}
