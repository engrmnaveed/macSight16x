// SPDX-License-Identifier: Apache-2.0

/// Who a process is, as far as the spike needs to know: the program that opened a watched file, made a permission
/// change or added a startup item. Its signing identifier and team are compared with constants and never kept.
enum ProcessBucket: String, ReportEnum {
    /// The spike's own lab tool: our team and the lab's signing identifier.
    case ourLab
    /// Any other program of our team (the host app, the client).
    case ours
    /// A browser, by its signing identifier (placeholders until confirmed: `BrowserSigning`).
    case safari, chrome, firefox
    /// A platform binary: a program that is part of macOS.
    case apple
    /// Signed ad hoc, or with no team: what an unsigned build or a program built on the Mac looks like.
    case adHocOrUnsigned
    /// Signed by some other team.
    case teamSigned
    /// The event named no process here (the field is optional and was empty).
    case absent

    static let ordered = allCases
}

/// Code-signing flags the classifier reads (`kern/cs_blobs.h` in the SDK's Kernel framework).
enum SigningFlags {
    /// `CS_ADHOC`, the same bit as `kSecCodeSignatureAdhoc` in the Security framework's `CSCommon.h`.
    static let adHoc: UInt32 = 0x0000_0002
}

/// The browsers' signing identifiers. **Verify**: none is given by the spike's plan or by Apple's public
/// documentation, and the project does not guess identifiers (`CLAUDE.md`, hard rule 8). Each stays `nil`, so that no
/// process is counted as that browser, until the probe on the test Mac has read it from a real install; filling one in
/// means changing `PlaceholderTests` with it.
enum BrowserSigning {
    static let safari: [UInt8]? = nil
    static let chrome: [UInt8]? = nil
    static let firefox: [UInt8]? = nil

    static let all: [(bucket: ProcessBucket, signingID: [UInt8]?)] = [
        (.safari, safari), (.chrome, chrome), (.firefox, firefox),
    ]
}

/// What the classifier is told about a process besides its two identifiers: numbers and a Boolean the system gives.
struct SigningFacts: Sendable, Equatable {
    var flags: UInt32 = 0
    var isPlatformBinary = false
}

/// Sorts a process into a `ProcessBucket`, from its signing identifier, its team, its code-signing flags and whether
/// it is a platform binary. Our own programs come first, then the browsers (only when signed by a team or by Apple,
/// never ad hoc), then Apple's, then ad hoc or no team, then any other team.
enum ProcessClassifier {
    static func bucket(
        signingID: Span<CChar>,
        teamID: Span<CChar>,
        facts: SigningFacts,
        own: OwnIdentity?
    ) -> ProcessBucket {
        let adHoc = facts.flags & SigningFlags.adHoc != 0
        if let own, !own.team.isEmpty, !adHoc, ObservedBytes.equals(teamID, own.team) {
            return ObservedBytes.equals(signingID, own.labSigningID) ? .ourLab : .ours
        }
        if !adHoc, facts.isPlatformBinary || !teamID.isEmpty, let browser = browser(signingID) {
            return browser
        }
        if facts.isPlatformBinary {
            return .apple
        }
        if adHoc || teamID.isEmpty {
            return .adHocOrUnsigned
        }
        return .teamSigned
    }

    private static func browser(_ signingID: Span<CChar>) -> ProcessBucket? {
        guard signingID.count <= ObservedBytes.longest else {
            return nil
        }
        for entry in BrowserSigning.all {
            if let constant = entry.signingID, ObservedBytes.equals(signingID, constant) {
                return entry.bucket
            }
        }
        return nil
    }
}
