// SPDX-License-Identifier: Apache-2.0

/// Whether the client knows the test account's home folder. The report says only this, never the folder.
enum HomeFolderState: String, ReportEnum {
    case unknown, known

    static let ordered = allCases
}

/// What one attempt to write the report came to.
enum ReportWriteOutcome: String, ReportEnum {
    case written
    /// The build carries no identifier of the client, so it has no folder to write into: a build made from the
    /// repository alone.
    case noFolder
    /// The report could not be made into bytes (`ReportFile.Failure`).
    case encodingFailed, tooLarge
    /// The report's folder did not exist and could not be made.
    case folderNotMade
    /// The folder could not be opened as a folder without following a link: a link stands somewhere in its path, it
    /// is not a folder, or the system refused.
    case folderNotOpened
    /// The folder is not a folder, belongs to another user than the client's, or a group or others may write in it; or
    /// its status could not be read.
    case folderRefused
    /// A temporary file left from an earlier write could not be removed.
    case staleNotRemoved
    /// The temporary file could not be made anew (something was already there), written in full and closed, synced
    /// to disk, or renamed over the report.
    case notOpened, notWritten, notSynced, notRenamed

    static let ordered = allCases
}

/// A count per write outcome.
struct WriteOutcomeCount: ReportRecord {
    var outcome = ReportWriteOutcome.written
    var count: UInt64 = 0
}

/// The client's own running: the messages it did not count, what it knows of the home folder, and what the report
/// itself cost.
struct RunRecord: ReportRecord {
    var homeFolder = HomeFolderState.unknown
    /// Working folders of the lab tool's program starts that were not a home folder, while none was known.
    var homeCandidatesRefused: UInt64 = 0
    /// The watch list's home entries added to the file client as mute targets.
    var homeTargetsAdded: UInt64 = 0
    /// Messages that were not notifications. The clients ask for none, so this stays at zero.
    var notNotify: UInt64 = 0
    /// Messages of an event type that is not on the allowed list. Also expected to stay at zero.
    var notOnList: UInt64 = 0
    /// Messages of an allowed kind that belongs to the other client.
    var otherClientsKind: UInt64 = 0
    /// Byte strings the system gave with no bytes but a length that is not zero: read as empty.
    var spansWithoutBytes: UInt64 = 0
    /// How long the state's lock was held while each report was made, in nanoseconds: every report before this one.
    var reportLockHeld = HistogramRecord()
    /// Every attempt to write the report, by outcome, every outcome listed. This report's own write is in the next.
    var reportWrites: [WriteOutcomeCount] = []
}
