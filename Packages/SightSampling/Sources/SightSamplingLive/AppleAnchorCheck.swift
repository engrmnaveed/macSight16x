// SPDX-License-Identifier: Apache-2.0

import Foundation
import Security

/// Who signed the program a running process runs, or an app on the disk, checked against two fixed requirement texts.
///
/// Self-contained, needing Foundation and Security only, so that the network filter can take this file as it is
/// (M2-01). The requirements are the literals `anchor apple generic` and `anchor apple`, each written once, at the one
/// call that makes it, here and nowhere else in the product; `Scripts/check-signing.swift` refuses a call that makes a
/// requirement anywhere else, or one here with anything but those literals. "Anchored to Apple" is the first: the
/// certificate chain ends at an Apple root, as Developer ID's, the App Store's and Apple's own all do. It does not mean
/// that Apple made the program.
///
/// Whether a program is part of macOS is the second, asked only of a signature that carries the platform flag and
/// passed the first (`confirmingFlag(of:applesOwn:)`). Whoever signs a file writes that flag, and a Developer ID
/// signature that carries it is still anchored to Apple; only Apple's own software satisfies `anchor apple`.
///
/// What one check of a process covers (`<Security/SecCode.h>`): the kernel's status of the running code, which says
/// whether what runs still matches the code directory it was started with; and the file at the running code's path,
/// matched to that code by the hash of its code directory. The requirement is evaluated on that file's certificates,
/// and the identifiers and flags are read from the same file. So it is the signature of the file on disk, matched to
/// what runs, not a reading of the process's memory. What a check of an app on the disk covers is said at
/// `app(at:checking:checkFileValidity:)`.
///
/// - The process is found by pid (`SecCodeCopyGuestWithAttributes`, `kSecGuestAttributePid`), never by opening a path.
/// - One `SecCodeCheckValidity` call against a requirement: success means valid and anchored; `errSecCSReqFailed`
///   means valid but not anchored, since the signature is checked before the requirement; a failure of the signature
///   itself, or a running code the kernel no longer holds valid, means invalid; anything else means it was not
///   checked, among them a file on disk that no longer matches the running code (`errSecCSStaticCodeChanged`).
/// - Where the check gave no answer and the signature names no team, the program is not valid all the same, but for the
///   exceptions that `withoutTeam(_:exceptFor:mayBeMacOS:reading:)` names, that file first.
/// - The check does no network work (`kSecCSNoNetworkAccess`, `<Security/CSCommon.h>`). Without it, validation may
///   check certificate revocation and notarization online, and Sight makes no network call but those hard rule 6
///   allows.
/// - The identifiers, the platform identifier and the ad hoc flag come from `SecCodeCopySigningInformation`
///   (`kSecCSSigningInformation`).
enum AppleAnchorCheck {
    /// What a signature is checked against: one of two fixed texts, in Apple's code signing requirement language.
    enum Requirement: Sendable {
        /// Signed with a certificate Apple issued to anyone, or by Apple.
        case appleIssued
        /// Signed by Apple, as its own software.
        case applesOwn

        /// The requirement, from its text.
        fileprivate func made() -> Result<SecRequirement, Failure> {
            var requirement: SecRequirement?
            let status = switch self {
            case .appleIssued:
                SecRequirementCreateWithString("anchor apple generic" as CFString, [], &requirement)
            case .applesOwn:
                SecRequirementCreateWithString("anchor apple" as CFString, [], &requirement)
            }
            return Self.made(requirement, status)
        }

        /// What the system made of a text, or why it made nothing. That is a failure of Sight's own, which says nothing
        /// of any program.
        static func made(_ requirement: SecRequirement?, _ status: OSStatus) -> Result<SecRequirement, Failure> {
            guard status == errSecSuccess, let requirement else { return .failure(.noRequirement(status)) }
            return .success(requirement)
        }
    }

    /// How the check against a requirement came out.
    enum Validity: Sendable, Equatable {
        case anchoredToApple
        case validWithoutAppleAnchor
        case invalid
    }

    /// What the system said of the program's signature. The identifiers are untrusted text.
    struct Signature: Sendable, Equatable {
        var identifier: String?
        var teamIdentifier: String?
        /// Whether the program is part of macOS. As `information(of:validity:)` reads it, only what the signature
        /// says; `check(pid:)` keeps it only where the signature is Apple's own.
        var isPlatformBinary: Bool
        var isAdHoc: Bool
        var validity: Validity
    }

    /// Why the signature could not be read.
    enum Failure: Error, Sendable, Equatable {
        case noSuchProcess
        case notPermitted
        /// Sight could not make the requirement to check against, so nothing was asked of the program.
        case noRequirement(OSStatus)
        case notChecked(OSStatus)
    }

    /// The signature of the program the process on `pid` runs, checked, with the platform flag only if it stands.
    ///
    /// `checkValidity` is the system's own call, named here and nowhere else; a test hands over another to see what
    /// the whole check asks the system. Another answer for `mayBeMacOS` shows a test what the system said.
    static func check(
        pid: pid_t,
        checkValidity: ValidityCall = SecCodeCheckValidity,
        mayBeMacOS: (SecCode) -> Bool = mayBeMacOS
    ) -> Result<Signature, Failure> {
        guest(pid: pid).flatMap { guest in
            signature(
                asking: { requirement in validity(of: guest, against: requirement, checkValidity: checkValidity) },
                reading: { validity in information(of: guest, validity: validity) },
                mayBeMacOS: { mayBeMacOS(guest) }
            )
        }
    }

    /// The signature `reading` gives for a validity, from what `asking` answers for each requirement: first who signed
    /// it, then, for the platform flag, whether it is Apple's own. The other two are for a first question that got no
    /// answer (`withoutTeam(_:exceptFor:mayBeMacOS:reading:)`).
    static func signature(
        asking: (Requirement) -> Result<Validity, Failure>,
        reading: (Validity) -> Result<Signature, Failure>,
        exceptFor unrelated: Set<OSStatus> = unrelatedStatuses,
        mayBeMacOS: () -> Bool = { true }
    ) -> Result<Signature, Failure> {
        switch asking(.appleIssued) {
        case let .success(validity):
            reading(validity).flatMap { read in confirmingFlag(of: read) { asking(.applesOwn) } }
        case let .failure(failure):
            withoutTeam(failure, exceptFor: unrelated, mayBeMacOS: mayBeMacOS, reading: reading)
        }
    }

    /// The signature of code whose check gave no answer, where it names no team and is not macOS's: not valid.
    ///
    /// macOS starts a program whose signature holds a few bytes of nonsense in place of certificates, or a certificate
    /// that is not meant for signing code, as long as it names no team (seen on macOS 27.2). The system has very many
    /// words for that, so this goes by a rule and not by a list of them. Left as not read, such a program would pass
    /// for a browser's in a browser's folder, for as long as it runs (docs/engineering/store.md §15.9).
    ///
    /// **What stays not read:**
    /// - *A signature that names a team,* since it may be that team's. Every browser's does but Safari's, also in a
    ///   file that is half written.
    /// - *Code that may be part of macOS* (`mayBeMacOS`), which names no team either. A failure can pass, and Safari's
    ///   programs would then be somebody else's.
    /// - *A failure that says nothing of the signature:* that the file is another than what runs, and the others in
    ///   `unrelated`; a system error number (`posixBase` and up); and every failure that is not of the check itself.
    ///
    /// **The price:** the system's check can fail for a moment, for a reason of its own. A sound program that names no
    /// team then counts as not valid until it ends.
    ///
    /// The system looks at the certificates before it compares the file with the code that runs. So this says who
    /// signed the file at the program's path, as every answer of `invalid` does.
    static func withoutTeam(
        _ failure: Failure,
        exceptFor unrelated: Set<OSStatus> = unrelatedStatuses,
        mayBeMacOS: () -> Bool,
        reading: (Validity) -> Result<Signature, Failure>
    ) -> Result<Signature, Failure> {
        guard case let .notChecked(status) = failure, status < posixBase, !unrelated.contains(status), !mayBeMacOS(),
              case var .success(signature) = reading(.invalid), signature.teamIdentifier == nil
        else { return .failure(failure) }
        signature.isPlatformBinary = false
        return .success(signature)
    }

    /// The signature read, with its platform flag only where it stands: on a signature that is Apple's own.
    ///
    /// `applesOwn` checks the same program against `Requirement.applesOwn`. It is asked only of a program that carries
    /// the flag on a signature anchored to Apple, since no other can be part of macOS. If the signature no longer holds
    /// by then, the program is not valid; if that check does not run to an answer, the signature was not checked.
    static func confirmingFlag(
        of read: Signature,
        applesOwn: () -> Result<Validity, Failure>
    ) -> Result<Signature, Failure> {
        guard read.isPlatformBinary else { return .success(read) }
        var signature = read
        signature.isPlatformBinary = false
        guard read.validity == .anchoredToApple else { return .success(signature) }
        return applesOwn().map { own in
            switch own {
            case .anchoredToApple: signature.isPlatformBinary = true
            case .validWithoutAppleAnchor: break
            case .invalid: signature.validity = .invalid
            }
            return signature
        }
    }

    // MARK: - An app on the disk

    /// What is looked at of an app on the disk.
    enum Extent: Sendable {
        /// Its own program, and the `Info.plist` that the program's signature covers: who signed the app. Nothing else
        /// that lies in the app is looked at, so **what is known of the app says nothing of another program in it.**
        case ownProgram

        /// Every file that its signature seals too, by the strict check (`kSecCSStrictValidate`), which also refuses a
        /// bundle with something beside its `Contents`: whether a folder is one app and holds nothing else. What
        /// changed inside code with a signature of its own is not found (architecture §16.9).
        case everything
    }

    /// The app in a bundle on the disk, whether it runs or not: the signature of its own program, checked against the
    /// same two requirements, and what its `Info.plist` says. It is looked at as far as `extent` says.
    ///
    /// The bundle is opened by its path, unlike in `check(pid:)`, since there may be no process. A check that does not
    /// run to an answer leaves the app without a signature, not without a place.
    static func app(
        at bundle: URL,
        checking extent: Extent = .ownProgram,
        checkFileValidity: FileValidityCall = SecStaticCodeCheckValidity
    ) -> AppOnDisk? {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(bundle as CFURL, [], &code) == errSecSuccess, let code,
              let values = try? information(of: code).get()
        else { return nil }
        let saysMacOS = signature(from: values, validity: .invalid).isPlatformBinary
        let checked = signature(
            asking: { requirement in
                fileValidity(of: code, against: requirement, extent, checkFileValidity: checkFileValidity)
            },
            reading: { validity in .success(signature(from: values, validity: validity)) },
            exceptFor: unrelatedStatuses.union(folderStatuses),
            mayBeMacOS: { saysMacOS }
        )
        let signature = try? checked.get()
        return AppOnDisk(
            signature: signature,
            passedStrictCheck: extent == .everything && !saysMacOS && signature?.validity == .anchoredToApple,
            program: values[kSecCodeInfoMainExecutable] as? URL,
            properties: values[kSecCodeInfoPList] as? NSDictionary
        )
    }

    /// What an app on the disk is. Every text of it is untrusted.
    struct AppOnDisk {
        /// Who signed its own program, or `nil` where the check did not run to an answer.
        let signature: Signature?
        /// Whether everything in it was looked at and passed the strict check. Never so for one that says it is part of
        /// macOS, nor for one that no team signed: the system asks who signed it first, and then looks no further.
        let passedStrictCheck: Bool
        /// Where its own program is, or `nil` where it has none.
        let program: URL?
        /// What its `Info.plist` says.
        let properties: NSDictionary?
    }

    /// The system's validity check of code on the disk, `SecStaticCodeCheckValidity`, as a value, so that a test can
    /// see what it is given. Its requirement is not optional, as in `ValidityCall`.
    typealias FileValidityCall = (SecStaticCode, SecCSFlags, SecRequirement) -> OSStatus

    /// The flag that leaves every file but the app's own program and its `Info.plist` alone.
    static let ownProgramOnly = SecCSFlags(rawValue: kSecCSDoNotValidateResources)

    /// The flag for the strict check of a bundle's structure and seal.
    static let strict = SecCSFlags(rawValue: kSecCSStrictValidate)

    /// The one validity check of code on the disk, against one of the fixed requirements, with no network work.
    static func fileValidity(
        of code: SecStaticCode,
        against text: Requirement,
        _ extent: Extent,
        checkFileValidity: FileValidityCall
    ) -> Result<Validity, Failure> {
        text.made().flatMap { requirement in
            switch extent {
            case .ownProgram: validity(status: checkFileValidity(code, [.noNetworkAccess, ownProgramOnly], requirement))
            case .everything: validity(status: checkFileValidity(code, [.noNetworkAccess, strict], requirement))
            }
        }
    }

    // MARK: - The parts of a check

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

    /// The one validity check, against one of the fixed requirements, with no network work.
    static func validity(
        of guest: SecCode,
        against text: Requirement,
        checkValidity: ValidityCall
    ) -> Result<Validity, Failure> {
        text.made().flatMap { requirement in
            validity(status: checkValidity(guest, [.noNetworkAccess], requirement))
        }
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

    /// Whether the kernel holds the running code for a part of macOS (`kSecCodeStatusPlatform`), or does not say. It
    /// goes by the code it started, where the platform flag in a file is what whoever signed the file wrote.
    static func mayBeMacOS(_ guest: SecCode) -> Bool {
        var information: CFDictionary?
        // The call takes running code too, and only of that does it give this information (`<Security/SecCode.h>`).
        // Swift knows it by its other type alone; both are the one type `__SecCode`.
        let code = unsafeBitCast(guest, to: SecStaticCode.self)
        let read = SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSDynamicInformation), &information)
        guard read == errSecSuccess, let status = (information as NSDictionary?)?[kSecCodeInfoStatus] as? NSNumber
        else { return true }
        return SecCodeStatus(rawValue: status.uint32Value).contains(.platform)
    }

    /// The identifiers and flags of the signature, read from the file at the running code's path, the same file the
    /// validity check looked at.
    static func information(of guest: SecCode, validity: Validity) -> Result<Signature, Failure> {
        var staticCode: SecStaticCode?
        let copied = SecCodeCopyStaticCode(guest, [], &staticCode)
        guard copied == errSecSuccess, let staticCode else { return .failure(failure(copied)) }
        return information(of: staticCode).map { signature(from: $0, validity: validity) }
    }

    /// What the system says of code on the disk, by its keys, or no value of a signature where the code has none.
    static func information(of code: SecStaticCode) -> Result<NSDictionary, Failure> {
        var information: CFDictionary?
        let read = SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &information)
        if read == errSecCSUnsigned {
            return .success([:])
        }
        guard read == errSecSuccess, let values = information as NSDictionary? else { return .failure(failure(read)) }
        return .success(values)
    }

    /// The signature in what the system says of some code. Code with no signature has no identifier, and is not valid
    /// whatever a check said.
    static func signature(from values: NSDictionary, validity: Validity) -> Signature {
        // Code with no signature flags has none set, so it is not ad hoc signed.
        let signatureFlags = (values[kSecCodeInfoFlags] as? NSNumber)?.uint32Value ?? 0
        let platform = (values[kSecCodeInfoPlatformIdentifier] as? NSNumber)?.intValue ?? 0
        return Signature(
            identifier: values[kSecCodeInfoIdentifier] as? String,
            teamIdentifier: values[kSecCodeInfoTeamIdentifier] as? String,
            isPlatformBinary: platform != 0,
            isAdHoc: signatureFlags & SecCodeSignatureFlags.adhoc.rawValue != 0,
            validity: values.allKeys.isEmpty ? .invalid : validity
        )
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

    /// The statuses of a check that gave no answer which say nothing of the signature, beside the system's error
    /// numbers (`posixBase` and up). `withoutTeam(_:exceptFor:mayBeMacOS:reading:)` leaves them as they are.
    static let unrelatedStatuses: Set<OSStatus> = [
        // The file is another than what runs, as of a browser that was updated and not opened again.
        errSecCSStaticCodeChanged,
        // The file cannot be read, or is gone.
        errSecCSSignatureNotVerifiable, errSecCSStaticCodeNotFound, errSecIO,
        // A fault of the system's. Nobody has seen a program bring it about.
        errSecCSInternalError,
    ]

    /// Of an app on the disk, those that say something of its folder and not of its signature. Read as not valid and
    /// with no team, the person's own browser would look like another build.
    static let folderStatuses: Set<OSStatus> = [errSecCSUnsealedAppRoot, errSecCSWeakResourceRules]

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
