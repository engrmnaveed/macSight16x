// SPDX-License-Identifier: Apache-2.0

import Foundation
import Security

/// What each status of the validity check says. It makes no call of the system's.
extension AppleAnchorCheck {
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

    /// The statuses of a check that gave no answer which say nothing of the signature.
    /// `withoutTeam(_:exceptFor:mayBeMacOS:reading:)` leaves them as they are.
    static let unrelatedStatuses = Set<OSStatus>([
        // The file is another than what runs, as of a browser that was updated and not opened again.
        errSecCSStaticCodeChanged,
        // The file cannot be read, or is gone.
        errSecCSSignatureNotVerifiable, errSecCSStaticCodeNotFound, errSecIO,
        // A fault of the system's. Nobody has seen a program bring it about.
        errSecCSInternalError,
        // A fault in how Sight asked, as where a later macOS takes a flag no more. Read as an answer, it would make
        // every program that names no team one that was not checked.
        errSecCSInvalidFlags, errSecCSInvalidObjectRef, errSecCSObjectRequired, errSecCSUnimplemented,
    ]).union(unreadableFileErrors.map { posixBase + $0 })

    /// The system error numbers that say that the file is gone, or that it or the volume it is on cannot be read, and
    /// those of a moment in which Sight or the system had no means to read it. Any other is an answer that whoever made
    /// the file can bring about, as `ELOOP` where an app's `Info.plist` is a link.
    ///
    /// `EPERM`, `EACCES` and `ESRCH` are failures of their own (`failure(_:)`).
    static let unreadableFileErrors = [
        ENOENT, ENOTDIR, EIO, ENXIO, ENODEV, ESTALE, ETIMEDOUT, EDEVERR, EBADF,
        EINTR, ENOMEM, EAGAIN, EDEADLK, EMFILE, ENFILE,
    ]

    /// Of an app on the disk, those that say something of its folder and not of its signature. Read as an answer about
    /// one that names no team, the person's own browser would look like another build.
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
