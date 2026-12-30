// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightSampling

/// The sampling provider's signing reader on this Mac: who signed the program one process runs, checked against the
/// fixed requirement `anchor apple generic`, and `anchor apple` if it says it is part of macOS (`AppleAnchorCheck`),
/// with the path it was read for (architecture §16.9).
///
/// What is checked is the kernel's status of the running code, and the file at its path matched to that code, with
/// the requirement evaluated on that file: the signature of the file on disk that the running code matches.
///
/// The path is the one the process reader reports for the same program, read the same way, before and after the
/// signature (`SigningRead`). Each read costs about a millisecond or more, so the provider makes it through a
/// `SigningQueue`, never on the pass's own actor.
public struct LiveSigningReader: SigningReader {
    let read: SigningRead<LiveProcessCalls, LiveSignatureCalls>

    /// Makes a reader.
    public init() {
        read = SigningRead(
            process: ProcessRead(calls: LiveProcessCalls(), personUserID: LiveProcessReader.currentUserID),
            signatures: LiveSignatureCalls()
        )
    }

    public func readSigning(of process: ProcessKey) -> Result<SignatureReading, ReadFailure> {
        read.reading(of: process)
    }
}

/// The signature call on this Mac, in the words of the seam.
struct LiveSignatureCalls: SignatureCalls {
    func signature(of pid: Int32) -> Result<SignatureFacts, ReadFailure> {
        Self.facts(AppleAnchorCheck.check(pid: pid))
    }

    /// What the check found, in the words of the seam: a signature with how far it was checked, or why there is none. A
    /// failure that says nothing of who signed the program is not supported, never a signature.
    static func facts(_ checked: Result<AppleAnchorCheck.Signature, AppleAnchorCheck.Failure>)
        -> Result<SignatureFacts, ReadFailure>
    {
        switch checked {
        case let .success(signature):
            .success(SignatureFacts(
                identifier: signature.identifier,
                teamIdentifier: signature.teamIdentifier,
                isPlatformBinary: signature.isPlatformBinary,
                isAdHoc: signature.isAdHoc,
                validity: Self.validity(signature.validity)
            ))
        case .failure(.noSuchProcess): .failure(.gone)
        case .failure(.notPermitted): .failure(.refused)
        case .failure(.notChecked), .failure(.noRequirement), .failure(.fileNamesNobody): .failure(.notSupported)
        }
    }

    static func validity(_ validity: AppleAnchorCheck.Validity) -> SignatureValidity {
        switch validity {
        case .anchoredToApple: .anchoredToApple
        case .validWithoutAppleAnchor: .validWithoutAppleAnchor
        case .invalid: .invalid
        case .notChecked: .notChecked
        }
    }
}
