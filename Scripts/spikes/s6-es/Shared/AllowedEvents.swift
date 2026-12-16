// SPDX-License-Identifier: Apache-2.0

// The only events the spike's client may ask for: seven kinds, every one a notification of something that has already
// happened, so the system waits for nothing the client does. This file is the one list of them. The client maps each
// kind to the system's constant in one place, and hands the system those constants in one call per client.

/// One of the two clients inside the spike's extension. Two are needed because the file client inverts its target-path
/// muting to the watch list, and process starts also have a target path: one inverted client would hide every program
/// start outside the watch list.
enum ClientRole: String, ReportEnum {
    /// Client P: process starts, forks and ends, permission changes and startup items. No muting but the system's
    /// default set.
    case processes
    /// Client F: file opens, with its target-path muting inverted to the watch list.
    case files

    static let ordered = allCases

    /// The kinds this client subscribes to.
    var kinds: [EventKind] {
        switch self {
        case .processes: AllowedEvents.processes
        case .files: AllowedEvents.files
        }
    }
}

/// An event kind the spike's clients may subscribe to. A closed list: adding a case here is the only way to add one,
/// and the review checklist in the spike's README covers every change to it. Each kind's notification is named in
/// `Client/Core/SystemEvents.swift`, the one file that maps a kind to the system's event type.
enum EventKind: String, ReportEnum {
    /// A program started in a process (a notification from macOS 10.15).
    case processStart
    /// A process made a child, before the child runs anything (a notification from macOS 10.15).
    case fork
    /// A process ended (a notification from macOS 10.15).
    case processEnd
    /// A privacy permission was granted, changed or removed (a notification from macOS 15.4).
    case permissionChange
    /// A startup item was added (a notification from macOS 13).
    case startupItemAdded
    /// A startup item was removed (a notification from macOS 13).
    case startupItemRemoved
    /// A file on the watch list was opened (a notification from macOS 10.15). Read or write comes from the
    /// open flags, so no close event is needed.
    case fileOpen

    static let ordered = allCases

    /// The client that subscribes to this kind. Each kind belongs to exactly one.
    var client: ClientRole {
        self == .fileOpen ? .files : .processes
    }
}

/// The allowed events, by client.
enum AllowedEvents {
    static let processes: [EventKind] = [
        .processStart, .fork, .processEnd, .permissionChange, .startupItemAdded, .startupItemRemoved,
    ]
    static let files: [EventKind] = [.fileOpen]
}

/// Which sequence numbers a message of a given version carries (`ESMessage.h`): the per-kind number from version 2,
/// and the per-client number from version 4. A number a message does not carry is never read.
enum SequenceFields {
    static func hasKindSequence(version: UInt32) -> Bool {
        version >= 2
    }

    static func hasClientSequence(version: UInt32) -> Bool {
        version >= 4
    }
}
