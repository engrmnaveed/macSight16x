// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// What the chooser chose for one kind of data file: the file in use, if any, which copy it is and why, and the newest
/// files used, to keep for the next choice.
public struct DataFileChoice<File: SignedDataFile>: Sendable {
    /// A file in use, read whole, and its identity: its sequence and the digest of its bytes.
    public struct InUse: Sendable {
        /// The file, as its reader read it.
        public let file: File

        /// The file's sequence and the SHA-256 digest of its bytes.
        public let identity: RegistryIdentity
    }

    /// The file in use, or `nil` when the bundled copy was refused and none is.
    public let inUse: InUse?

    /// Which copy is in use, and why.
    public let outcome: DataFileOutcome<File.Refusal>

    /// The newest file of each kind used, with this choice's kind brought up to date.
    public let accepted: AcceptedDataFiles

    /// Writes the outcome to the log as one line: the kind and the name of the outcome's case. It is fixed text only,
    /// with nothing from either copy, no path and no key. A bundled copy refused is an error, since a release never
    /// ships one (the digest is compiled from the file in the same build).
    public func log(to log: SightLog = SightLog(.actors)) {
        if outcome.copyInUse == nil {
            log.error("Data file \(File.kind, privacy: .public): \(outcome, privacy: .public)")
        } else {
            log.notice("Data file \(File.kind, privacy: .public): \(outcome, privacy: .public)")
        }
    }
}

public extension DataFileChoice where File == AgentRegistry {
    /// The matcher for the registry in use, or the matcher that recognizes nothing when none is.
    var matcher: AgentMatcher {
        guard let inUse else { return .empty }
        return AgentMatcher(inUse.file, digest: inUse.identity.digest)
    }
}
