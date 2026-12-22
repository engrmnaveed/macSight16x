// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// One process as the connection inspector shows it (B10's Process, PID, Signed by and Parent chain): what the process
/// table knows of it, and nothing it does not. It never holds the account a process runs as, its arguments or its
/// working folder.
///
/// It is not `Codable`: it is made again from the process table.
public struct InspectedProcess: Sendable, Equatable {
    /// Which process: its identifier and the moment it started.
    public let key: ProcessKey

    /// Its short name, as observed. Untrusted.
    public let name: Observed<ObservedString>

    /// The path of its program, as observed. Untrusted: it is shown, and never opened or looked up.
    public let path: Observed<ObservedString>

    /// Who signed its program, with how far that was checked.
    public let signing: Observed<SigningIdentity>

    /// The process of a record.
    init(_ record: ObservedProcess) {
        key = record.key
        name = record.name
        path = record.executablePath
        signing = record.signing
    }

    /// The process of a record whose account is not the one that made the connection: its key alone.
    init(unnamed record: ObservedProcess) {
        key = record.key
        name = .unknown(.notReported)
        path = .unknown(.notReported)
        signing = .unknown(.notReported)
    }
}

extension InspectedProcess: PlaceholderPrinting {
    /// A fixed placeholder. The name and the path are never printed.
    public static let placeholder = "<inspected process>"
}
