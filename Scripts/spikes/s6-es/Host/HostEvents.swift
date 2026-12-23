// SPDX-License-Identifier: Apache-2.0

/// What the host records, by fixed names: never a path, a name or an identifier it was given.
enum HostEventKind: String, CaseIterable, Sendable {
    case hostStarted
    case extensionNotEmbedded
    case activationAsked
    case activationNeedsApproval
    case activationReplacing
    case activationCompleted
    case activationCompletesAfterRestart
    case activationFailed
    case deactivationAsked
    case deactivationNeedsApproval
    case deactivationCompleted
    case deactivationCompletesAfterRestart
    case deactivationFailed
    /// What the system knows of the client: one event for each copy, or `statusNone` when it knows of none.
    /// `statusFinished` says that the system called the request done, which it may do or not (**Verify**).
    case statusAsked
    case statusFound
    case statusNone
    case statusFinished
    case statusFailed
    /// The client's report is recent and both its clients are listening, or not: seconds since the report was written,
    /// then for each of the two clients how often one was started, and how often one was refused as not permitted.
    case clientReporting
    case clientNotReporting
    case reportMissing
    case reportTooLarge
    case reportNotDecoded
    case reportNotSaved
    case reportSaved
    /// One of the host's own permissions, as the system gives it without asking.
    case permissionState
    /// A prompt was asked for, and the call that asked for it came back. Some calls come back before the person has
    /// answered, so a state read later (`permissionState`) is the one that counts.
    case promptAsked
    case promptReturned
    /// A permission database was tried: opened (0 or 1), bytes of its header read, and the error number.
    case databaseTried
    /// The folder that holds the system's containers was listed, to look for the account's own database: listed (0 or
    /// 1), how many databases were found, and the error number.
    case containersListed
    /// The host as a startup item: its state as the system numbers it (0 not registered, 1 enabled, 2 needs approval,
    /// 3 not found), and what adding and removing it came to.
    case startupItemState
    case startupItemAdded
    case startupItemNotAdded
    case startupItemRemoved
    case startupItemNotRemoved
}

/// What the host asks the system about the client, and the event each answer is recorded as. No answer to one kind of
/// request is ever recorded as another's.
enum ExtensionRequestKind: CaseIterable, Sendable {
    case activation, deactivation, properties

    /// The system called the request done, at once or only after a restart.
    func finished(afterRestart: Bool) -> HostEventKind {
        switch self {
        case .activation: afterRestart ? .activationCompletesAfterRestart : .activationCompleted
        case .deactivation: afterRestart ? .deactivationCompletesAfterRestart : .deactivationCompleted
        case .properties: .statusFinished
        }
    }

    var failed: HostEventKind {
        switch self {
        case .activation: .activationFailed
        case .deactivation: .deactivationFailed
        case .properties: .statusFailed
        }
    }

    /// The events for the copies of the client the system knows, each given as its numbers.
    static func status(ofCopies copies: [[Int64]]) -> [(kind: HostEventKind, numbers: [Int64])] {
        copies.isEmpty ? [(.statusNone, [])] : copies.map { (.statusFound, $0) }
    }
}

/// A fixed word an event may show beside its numbers: a case of one of the host's or the report's own enumerations,
/// never text from outside.
protocol HostWord: Sendable {
    var rawValue: String { get }
}

extension PermissionKind: HostWord {}

/// A permission of the host's own, as far as the system's calls tell it.
enum PermissionState: String, CaseIterable, HostWord {
    case allowed
    /// Allowed in part: chosen contacts or photos, or adding calendar events only.
    case limited
    case denied
    /// Refused by a rule the person cannot change.
    case restricted
    case notAsked
    /// Not allowed, from a call that does not say whether the person refused or was never asked.
    case notAllowed
    /// The app whose permission was asked for does not run.
    case targetNotRunning
    case unknown
}

/// One event: when it was, its kind, its fixed words, and its numbers (an error's code, a state as 0 or 1, a version
/// stamp).
struct HostEvent: Identifiable, Sendable {
    let id: Int
    /// The wall clock, in milliseconds since 1970.
    let timeMs: Int64
    let kind: HostEventKind
    let words: [any HostWord]
    let numbers: [Int64]

    /// The event as the window shows it: fixed names and numbers.
    var text: String {
        ([kind.rawValue] + words.map(\.rawValue) + numbers.map(String.init)).joined(separator: " ")
    }
}

/// An event as the host saves it.
struct SavedHostEvent: Codable, Sendable, Equatable {
    let timeMs: Int64
    let event: String
    let words: [String]
    let numbers: [Int64]

    init(_ event: HostEvent) {
        timeMs = event.timeMs
        self.event = event.kind.rawValue
        words = event.words.map(\.rawValue)
        numbers = event.numbers
    }
}
