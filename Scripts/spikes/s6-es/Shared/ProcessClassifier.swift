// SPDX-License-Identifier: Apache-2.0

/// Who a process is, as far as the spike needs to know: the program that opened a watched file, made a permission
/// change or added a startup item. Its signing identifier and team are compared with constants and never kept.
enum ProcessBucket: String, ReportEnum {
    /// The spike's own lab tool: our team, the lab's signing identifier, and a signature of a kind our signed build has
    /// (`SignatureCategory`).
    case ourLab
    /// Any other program of our team with such a signature (the host app, the client).
    case ours
    /// A browser, by its signing identifier with its signer, and a signature of a kind that signer gives (placeholders
    /// until confirmed: `BrowserSigning`).
    case safari, chrome, firefox
    /// A platform binary: a program that is part of macOS.
    case apple
    /// Signed ad hoc, or with no team: what an unsigned build or a program built on the Mac looks like.
    case adHocOrUnsigned
    /// Signed by some other team, or carrying our team without a signature of a kind our signed build has.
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

/// How the kernel validated a program's signature: the process's validation category, which a message carries from
/// version 10 (`ESMessageCore.h`). Its values are those `ESTypes.h` declares for `es_cs_validation_category_t`.
///
/// A signature the kernel holds valid says only that the code matches its signature, and Endpoint Security has no role
/// in checking who signed it (`ESMessageCore.h`): a program signed on the Mac can carry any team. So a program is ours
/// only when the kernel also says its signature was accepted under a policy our signed build is signed for. The spike's
/// signed build carries a development signature (the test Mac's development profile); a Developer ID build would carry
/// that category. Which category the lab tool shows on the test Mac is to be confirmed there (**Verify**).
enum SignatureCategory {
    /// The first message version that carries the category. Below it no program is ours and none is a browser,
    /// whatever it carries.
    static let firstVersion: UInt32 = 10
    /// PLATFORM, 1: a program validated as part of macOS.
    static let platform: UInt32 = 1
    /// DEVELOPMENT, 3: a development signature.
    static let development: UInt32 = 3
    /// APP_STORE, 4: an App Store signature.
    static let appStore: UInt32 = 4
    /// DEVELOPER_ID, 6: a Developer ID signature.
    static let developerID: UInt32 = 6

    /// Whether a category is one our signed build has. `nil`, a message version without the category, is not. Every
    /// other category is not: among them local signing, ad hoc and platform, TestFlight, the App Store, enterprise,
    /// Rosetta, out-of-process compiled code, none and invalid.
    static func isOurs(_ category: UInt32?) -> Bool {
        category == development || category == developerID
    }

    /// Whether a category is one a browser's signer gives: the platform for a browser that is part of macOS, Developer
    /// ID or the App Store for a browser of a team. `nil`, a message version without the category, is neither, and so
    /// is every other category, local signing among them: a program signed on the Mac can carry any team. Which
    /// category each browser shows is to be confirmed on the test Mac with its signature (**Verify**).
    static func isBrowsers(_ category: UInt32?, signer: BrowserSigner) -> Bool {
        switch signer {
        case .platform:
            category == platform
        case .team:
            category == developerID || category == appStore
        }
    }
}

/// Who signs a browser: macOS itself (a platform binary, as Safari is expected to be), or one team.
enum BrowserSigner: Sendable, Equatable {
    case platform
    case team(BrowserTeam)
}

/// A browser maker's team: 1 to 32 ASCII letters and digits, never empty, so that no browser is ever matched by its
/// signing identifier alone.
struct BrowserTeam: Sendable, Equatable {
    let bytes: [UInt8]

    init?(_ bytes: [UInt8]) {
        guard (1 ... 32).contains(bytes.count),
              bytes.allSatisfy({ ObservedBytes.isLetter($0) || ObservedBytes.isDigit($0) })
        else {
            return nil
        }
        self.bytes = bytes
    }
}

/// A browser's signature: its signing identifier, which is never empty, with its signer. A process is that browser
/// only when both match and its validation category is one that signer gives (`ProcessClassifier`).
struct BrowserSignature: Sendable, Equatable {
    let signingID: [UInt8]
    let signer: BrowserSigner

    init?(signingID: [UInt8], signer: BrowserSigner) {
        guard (1 ... 255).contains(signingID.count) else {
            return nil
        }
        self.signingID = signingID
        self.signer = signer
    }
}

/// The browsers' signatures. **Verify**: none is given by the spike's plan or by Apple's public documentation, and the
/// project does not guess identifiers (`CLAUDE.md`, hard rule 8). Each stays `nil`, so that no process is counted as
/// that browser, until the probe on the test Mac has read its signing identifier and its signer from a real install.
/// A signature cannot be made without its signer; Safari's is the platform, and each other browser's is its team
/// (`PlaceholderTests` holds both, and filling one in means changing that test with it).
enum BrowserSigning {
    static let safari: BrowserSignature? = nil
    static let chrome: BrowserSignature? = nil
    static let firefox: BrowserSignature? = nil

    static let all: [(bucket: ProcessBucket, signature: BrowserSignature?)] = [
        (.safari, safari), (.chrome, chrome), (.firefox, firefox),
    ]
}

/// What the classifier is told about a process besides its two identifiers: numbers and a Boolean the system gives.
struct SigningFacts: Sendable, Equatable {
    var flags: UInt32 = 0
    var isPlatformBinary = false
    /// The validation category, or `nil` when the message's version does not carry it (`SignatureCategory`).
    var category: UInt32?
}

/// Sorts a process into a `ProcessBucket`, from its signing identifier, its team, its code-signing flags, whether it
/// is a platform binary and its validation category. Our own programs come first (our team, not ad hoc, and a category
/// our signed build has), then the browsers (signing identifier and signer both, and a category that signer gives,
/// never ad hoc), then Apple's, then ad hoc or no team, then any other team.
enum ProcessClassifier {
    static func bucket(
        signingID: Span<CChar>,
        teamID: Span<CChar>,
        facts: SigningFacts,
        own: OwnIdentity?,
        browsers: [(bucket: ProcessBucket, signature: BrowserSignature?)] = BrowserSigning.all
    ) -> ProcessBucket {
        let adHoc = facts.flags & SigningFlags.adHoc != 0
        if let own, !own.team.isEmpty, !adHoc, SignatureCategory.isOurs(facts.category),
           ObservedBytes.equals(teamID, own.team)
        {
            return ObservedBytes.equals(signingID, own.labSigningID) ? .ourLab : .ours
        }
        if !adHoc, let browser = browser(signingID, teamID, facts: facts, in: browsers) {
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

    /// The browser whose signing identifier and signer both match, with a category that signer gives, if any.
    private static func browser(
        _ signingID: Span<CChar>,
        _ teamID: Span<CChar>,
        facts: SigningFacts,
        in browsers: [(bucket: ProcessBucket, signature: BrowserSignature?)]
    ) -> ProcessBucket? {
        guard signingID.count <= ObservedBytes.longest, teamID.count <= ObservedBytes.longest else {
            return nil
        }
        for entry in browsers {
            guard let signature = entry.signature, ObservedBytes.equals(signingID, signature.signingID),
                  SignatureCategory.isBrowsers(facts.category, signer: signature.signer)
            else {
                continue
            }
            switch signature.signer {
            case .platform:
                if facts.isPlatformBinary {
                    return entry.bucket
                }
            case let .team(team):
                if !teamID.isEmpty, ObservedBytes.equals(teamID, team.bytes) {
                    return entry.bucket
                }
            }
        }
        return nil
    }
}
