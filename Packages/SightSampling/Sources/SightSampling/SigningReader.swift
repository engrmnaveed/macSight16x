// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// The seam behind which the sampling provider reads who signed the program a process runs.
///
/// The live reader (the Security framework, by pid, with one check against the fixed requirement text) is M2-00's
/// third part, with the queue and the cache in front of it. Tests use scripted readers.
public protocol SigningReader: Sendable {
    /// Who signed the program this very process runs, how far that was checked, and the path of the program it was
    /// read for, or why it could not be read: `gone` when the pid went to another process or the program changed while
    /// it was read.
    func readSigning(of process: ProcessKey) -> Result<SignatureReading, ReadFailure>
}
