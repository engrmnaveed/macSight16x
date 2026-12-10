// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The seam behind which the sampling provider reads the sockets a process holds.
///
/// The live reader (`libproc`'s descriptor list and socket details, for the person's own processes) is M2-00's fourth
/// part, with its caps. Tests use scripted readers.
public protocol SocketReader: Sendable {
    /// Every Internet socket this very process holds now, as far as the reader got, or why none could be read:
    /// `gone` when the process exited or its pid went to another process.
    func readSockets(of process: ProcessKey) -> SocketsReading
}
