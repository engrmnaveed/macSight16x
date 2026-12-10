// SPDX-License-Identifier: Apache-2.0

import Foundation
import Security

/// Who signed the program a running process runs, checked against the one fixed requirement text.
///
/// Self-contained, needing Foundation and Security only, so that the network filter can take this file as it is
/// (M2-01). The requirement is the literal `anchor apple generic`, written once, at the one call in the repository
/// that makes a requirement; `Scripts/check-signing.swift` refuses a call that makes one anywhere else, or this one
/// with anything but that literal. "Anchored to Apple" means the certificate chain ends at an Apple root: Developer
/// ID, the App Store and Apple's own software all do. It does not mean that Apple made the program.
///
/// What one check covers (`<Security/SecCode.h>`): the kernel's status of the running code, which says whether what
/// runs still matches the code directory it was started with; and the file at the running code's path, matched to
/// that code by the hash of its code directory. The requirement is evaluated on that file's certificates, and the
/// identifiers and flags are read from the same file. So it is the signature of the file on disk, matched to what
/// runs, not a reading of the process's memory.
///
/// - The process is found by pid (`SecCodeCopyGuestWithAttributes`, `kSecGuestAttributePid`), never by opening a path.
/// - One `SecCodeCheckValidity` call against the requirement: success means valid and anchored; `errSecCSReqFailed`
///   means valid but not anchored, since the signature is checked before the requirement; a failure of the signature
///   itself, or a running code the kernel no longer holds valid, means invalid; anything else means it was not
///   checked, among them a file on disk that no longer matches the running code (`errSecCSStaticCodeChanged`).
/// - The check does no network work (`kSecCSNoNetworkAccess`, `<Security/CSCommon.h>`). Without it, validation may
///   check certificate revocation and notarization online, and Sight makes no network call but those hard rule 6
///   allows.
/// - The identifiers, the platform identifier and the ad hoc flag come from `SecCodeCopySigningInformation`
///   (`kSecCSSigningInformation`).
enum AppleAnchorCheck {
    /// How the check against the requirement came out.
    enum Validity: Sendable, Equatable {
        case anchoredToApple
        case validWithoutAppleAnchor
        case invalid
    }

    /// What the system said of the program's signature. The identifiers are untrusted text.
    struct Signature: Sendable, Equatable {
        var identifier: String?
        var teamIdentifier: String?
        var isPlatformBinary: Bool
        var isAdHoc: Bool
        var validity: Validity
    }

    /// Why the signature could not be read.
    enum Failure: Error, Sendable, Equatable {
        case noSuchProcess
        case notPermitted
        case notChecked(OSStatus)
    }

    /// The signature of the program the process on `pid` runs, checked against the requirement.
    static func check(pid: pid_t) -> Result<Signature, Failure> {
        guest(pid: pid).flatMap { guest in
            validity(of: guest).flatMap { validity in information(of: guest, validity: validity) }
        }
    }

    /// The running code of the process on `pid`.
    static func guest(pid: pid_t) -> Result<SecCode, Failure> {
        var guest: SecCode?
        let found = SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributePid: pid] as CFDictionary, [], &guest)
        guard found == errSecSuccess, let guest else { return .failure(failure(found)) }
        return .success(guest)
    }

    /// The system's validity check, `SecCodeCheckValidity`, as a value, so that a test can see what it is given. Its
    /// requirement is not optional: the check is never made against no requirement, which every valid signature
    /// passes.
    typealias ValidityCall = (SecCode, SecCSFlags, SecRequirement) -> OSStatus

    /// The one validity check, against the fixed requirement, with no network work.
    static func validity(
        of guest: SecCode,
        checkValidity: ValidityCall = SecCodeCheckValidity
    ) -> Result<Validity, Failure> {
        var requirement: SecRequirement?
        let made = SecRequirementCreateWithString("anchor apple generic" as CFString, [], &requirement)
        guard made == errSecSuccess, let requirement else { return .failure(.notChecked(made)) }
        return validity(status: checkValidity(guest, [.noNetworkAccess], requirement))
    }

    /// What a status of the validity check says.
    static func validity(status: OSStatus) -> Result<Validity, Failure> {
        switch status {
        case errSecSuccess: .success(.anchoredToApple)
        case errSecCSReqFailed: .success(.validWithoutAppleAnchor)
        case _ where invalidSignatureStatuses.contains(status): .success(.invalid)
        default: .failure(failure(status))
        }
    }

    /// The identifiers and flags of the signature, read from the file at the running code's path, the same file the
    /// validity check matched to the running code.
    static func information(of guest: SecCode, validity: Validity) -> Result<Signature, Failure> {
        var staticCode: SecStaticCode?
        let copied = SecCodeCopyStaticCode(guest, [], &staticCode)
        guard copied == errSecSuccess, let staticCode else { return .failure(failure(copied)) }
        var information: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        let read = SecCodeCopySigningInformation(staticCode, flags, &information)
        if read == errSecCSUnsigned {
            return .success(Signature(
                identifier: nil,
                teamIdentifier: nil,
                isPlatformBinary: false,
                isAdHoc: false,
                validity: .invalid
            ))
        }
        guard read == errSecSuccess, let values = information as NSDictionary? else { return .failure(failure(read)) }
        // Code with no signature flags has none set, so it is not ad hoc signed.
        let signatureFlags = (values[kSecCodeInfoFlags] as? NSNumber)?.uint32Value ?? 0
        let platform = (values[kSecCodeInfoPlatformIdentifier] as? NSNumber)?.intValue ?? 0
        return .success(Signature(
            identifier: values[kSecCodeInfoIdentifier] as? String,
            teamIdentifier: values[kSecCodeInfoTeamIdentifier] as? String,
            isPlatformBinary: platform != 0,
            isAdHoc: signatureFlags & SecCodeSignatureFlags.adhoc.rawValue != 0,
            validity: validity
        ))
    }

    /// The statuses `SecCodeCheckValidity` returns when the signature itself fails: there is none, it is damaged, or
    /// the kernel says the running code is not valid (`<Security/CSCommon.h>`). Any other failure means the check did
    /// not run to an answer, which is not the same as a bad signature.
    ///
    /// `errSecCSStaticCodeChanged` is not among them: it comes after the running code was found valid, and says that
    /// the file at its path no longer matches it, as when an app is updated in place while it runs. The requirement
    /// is evaluated on that file, so the anchor was not checked.
    static let invalidSignatureStatuses: Set<OSStatus> = [
        errSecCSUnsigned, errSecCSSignatureFailed, errSecCSSignatureUnsupported, errSecCSSignatureInvalid,
        errSecCSBadObjectFormat, errSecCSBadBundleFormat, errSecCSBadDictionaryFormat, errSecCSInfoPlistFailed,
        errSecCSResourcesNotSealed, errSecCSResourcesNotFound, errSecCSResourcesInvalid, errSecCSBadResource,
        errSecCSResourceRulesInvalid, errSecCSResourceDirectoryFailed, errSecCSNoMainExecutable,
        errSecCSUnsignedNestedCode, errSecCSBadNestedCode, errSecCSGuestInvalid,
    ]

    /// The Security framework reports a missing process as `errSecCSNoSuchCode`, or as a system error number plus
    /// 100,000 (`kPOSIXErrorBase` in CoreServices' `MacErrors.h`).
    static func failure(_ status: OSStatus) -> Failure {
        switch status {
        case errSecCSNoSuchCode, posixBase + ESRCH: .noSuchProcess
        case posixBase + EPERM, posixBase + EACCES: .notPermitted
        default: .notChecked(status)
        }
    }

    /// `kPOSIXErrorBase`: the Security framework's statuses for system error numbers start here.
    static let posixBase: OSStatus = 100_000
}
