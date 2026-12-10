// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// The seam behind which the sampling provider reads who signed the program a process runs.
///
/// The live reader is `LiveSigningReader` (the Security framework, by pid, with one check against the fixed
/// requirement text), read through a `SigningQueue`, which keeps what it read in a `SigningBook`. The path of a
/// reading is the process reader's own text for the same program. Tests use scripted readers.
public protocol SigningReader: Sendable {
    /// Who signed the program this very process runs, how far that was checked, and the path of the program it was
    /// read for, or why it could not be read: `gone` when the pid went to another process or the program changed while
    /// it was read.
    func readSigning(of process: ProcessKey) -> Result<SignatureReading, ReadFailure>
}
