// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// The call the live signing reader makes: who signed the program the process on a pid runs, and how far that was
/// checked against the fixed requirements (`SightSamplingLive/AppleAnchorCheck.swift`).
package protocol SignatureCalls: Sendable {
    /// The signature of the program the process on `pid` runs now, or why it could not be read: `gone` when no
    /// process holds the pid.
    func signature(of pid: Int32) -> Result<SignatureFacts, ReadFailure>
}

/// What the system said of one running program's signature. The identifiers are untrusted text.
package struct SignatureFacts: Sendable, Hashable {
    /// The identifier the signature names, or `nil` when it names none, as for a program with no signature.
    package var identifier: String?

    /// The team the signature names, or `nil` when it names none.
    package var teamIdentifier: String?

    /// Whether the program is part of macOS: its signature carries the platform flag and satisfies `anchor apple`.
    package var isPlatformBinary: Bool
    package var isAdHoc: Bool

    /// How the check against `anchor apple generic` came out.
    package var validity: SignatureValidity

    package init(
        identifier: String?,
        teamIdentifier: String?,
        isPlatformBinary: Bool,
        isAdHoc: Bool,
        validity: SignatureValidity
    ) {
        self.identifier = identifier
        self.teamIdentifier = teamIdentifier
        self.isPlatformBinary = isPlatformBinary
        self.isAdHoc = isAdHoc
        self.validity = validity
    }
}

/// The rule that makes one signature reading for one process (architecture §16.9).
///
/// The path a signature is read for is the path the process reader reports for the same program: the same call
/// (`proc_pidpath`) decoded the same way (`ProcessRead.executablePath(of:)`), never a path from the Security
/// framework, which may differ (symlinks, firmlinks, `/private`) and would make every signature "not known" in the
/// pass. It is read before the signature and again after it; if the pid went to another process, the process exited
/// or its program's path changed in between, the reading is `gone`, since the signature may be of either program.
package struct SigningRead<Calls: ProcessCalls, Signatures: SignatureCalls>: Sendable {
    let process: ProcessRead<Calls>
    let signatures: Signatures

    package init(process: ProcessRead<Calls>, signatures: Signatures) {
        self.process = process
        self.signatures = signatures
    }

    /// Who signed the program this very process runs, with the path it was read for.
    package func reading(of key: ProcessKey) -> Result<SignatureReading, ReadFailure> {
        let before: ObservedString
        switch process.executablePath(of: key) {
        case let .success(path): before = path
        case let .failure(failure): return .failure(failure)
        }
        let facts: SignatureFacts
        switch signatures.signature(of: key.pid) {
        case let .success(read): facts = read
        case let .failure(failure): return .failure(failure)
        }
        switch process.executablePath(of: key) {
        case let .success(after) where after == before: break
        case .success: return .failure(.gone)
        case let .failure(failure): return .failure(failure)
        }
        // A signature that names no identifier cannot be a `SigningIdentity`: the record says the signature was not
        // read. (Code with no signature at all is rare on Apple silicon, where native code must be signed.)
        guard let identifier = facts.identifier else { return .failure(.notSupported) }
        return .success(SignatureReading(
            identity: SigningIdentity(
                signingIdentifier: ObservedString(identifier),
                teamIdentifier: facts.teamIdentifier.map(ObservedString.init),
                isPlatformBinary: facts.isPlatformBinary,
                isAdHoc: facts.isAdHoc,
                validity: facts.validity
            ),
            path: before
        ))
    }
}
