// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// What one look found, read through the seams: the processes, the signatures known so far, and the sockets.
public struct LookFindings: Sendable, Hashable {
    /// Every process the system listed, or why the list could not be read. A look whose list failed saw nothing.
    public var processes: Result<ProcessList, ReadFailure>

    /// The signatures read so far, for the processes they belong to. A process without one reads `notReported`, and a
    /// signature read between two looks is reported at the next.
    public var signing: [ProcessKey: SigningIdentity]

    /// The sockets of the person's processes, as far as the look read them. A process of the person's with no entry
    /// was not read: the look stopped at its cap first.
    public var sockets: [ProcessKey: SocketsReading]

    /// Makes the findings of one look.
    public init(
        processes: Result<ProcessList, ReadFailure>,
        signing: [ProcessKey: SigningIdentity],
        sockets: [ProcessKey: SocketsReading]
    ) {
        self.processes = processes
        self.signing = signing
        self.sockets = sockets
    }
}
