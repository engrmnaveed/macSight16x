// SPDX-License-Identifier: Apache-2.0

import Darwin
import Foundation
import Security

/// Reads the facts from the running system, through documented calls only, and needs no privilege.
///
/// - `proc_pidpath`, `proc_listchildpids` and `proc_pidinfo` are declared in `<libproc.h>`; the
///   `PROC_PIDT_SHORTBSDINFO` form of `proc_pidinfo` and `struct proc_bsdshortinfo` in `<sys/proc_info.h>`.
///   Only the parent's id is taken from that structure.
/// - `SecCodeCopyGuestWithAttributes`, `SecCodeCopyStaticCode`, `SecCodeCopySigningInformation` and
///   `SecCodeCheckValidity` are declared in `<Security/SecCode.h>`, `SecRequirementCreateWithString` in
///   `<Security/SecRequirement.h>`, and the status codes in `<Security/CSCommon.h>`.
/// - `getpwuid` and `realpath` name the home folder.
///
/// It never asks for a process's arguments, environment or working directory.
public struct LiveSystem: ProcessSource {
    /// Makes a reader of the running system.
    public init() {}

    public var homeFolders: [String] {
        guard let entry = getpwuid(getuid()), let directory = entry.pointee.pw_dir else {
            return []
        }
        let home = String(cString: directory)
        guard let resolved = realpath(home, nil) else {
            return [home]
        }
        defer { free(resolved) }
        return [home, String(cString: resolved)]
    }

    public func parentID(of pid: Int32) -> Observation<Int32> {
        var info = proc_bsdshortinfo()
        let size = Int32(MemoryLayout<proc_bsdshortinfo>.size)
        errno = 0
        guard proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &info, size) == size else {
            return .notRead(Self.failure(errno: errno))
        }
        return .read(Int32(truncatingIfNeeded: info.pbsi_ppid))
    }

    public func childIDs(of pid: Int32) -> Observation<[Int32]> {
        // `proc_listchildpids` returns how many ids it wrote. A full buffer may have been cut, so grow it.
        for capacity in [128, 1024, 8192] {
            var buffer = [Int32](repeating: 0, count: capacity)
            errno = 0
            let count = buffer.withUnsafeMutableBytes { raw in
                proc_listchildpids(pid, raw.baseAddress, Int32(raw.count))
            }
            guard count >= 0 else {
                return .notRead(Self.failure(errno: errno))
            }
            if Int(count) < capacity {
                return .read(buffer.prefix(Int(count)).filter { $0 > 0 })
            }
        }
        return .notRead(.other(ENOMEM))
    }

    public func executablePath(of pid: Int32) -> Observation<String> {
        var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        errno = 0
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else {
            return .notRead(Self.failure(errno: errno))
        }
        // A name that is not valid UTF-8 is shown with replacement characters, not dropped.
        // swiftlint:disable:next optional_data_string_conversion
        return .read(String(decoding: buffer.prefix(Int(length)), as: UTF8.self))
    }

    public func signing(of pid: Int32) -> Observation<SigningFacts> {
        var guest: SecCode?
        let attributes = [kSecGuestAttributePid: pid] as CFDictionary
        let found = SecCodeCopyGuestWithAttributes(nil, attributes, [], &guest)
        guard found == errSecSuccess, let guest else {
            return .notRead(Self.failure(status: found))
        }
        var staticCode: SecStaticCode?
        let copied = SecCodeCopyStaticCode(guest, [], &staticCode)
        guard copied == errSecSuccess, let staticCode else {
            return .notRead(Self.failure(status: copied))
        }
        var information: CFDictionary?
        let read = SecCodeCopySigningInformation(
            staticCode,
            SecCSFlags(rawValue: kSecCSSigningInformation),
            &information
        )
        if read == errSecCSUnsigned {
            return .read(SigningFacts(
                identifier: nil,
                teamIdentifier: nil,
                isPlatformBinary: false,
                isAdHoc: false,
                appleAnchor: .invalid(status: read)
            ))
        }
        guard read == errSecSuccess, let values = information as NSDictionary? else {
            return .notRead(Self.failure(status: read))
        }
        return .read(Self.facts(from: values, guest: guest))
    }

    private static func facts(from values: NSDictionary, guest: SecCode) -> SigningFacts {
        // Code with no signature has no flags, and is not ad hoc signed.
        let flags = (values[kSecCodeInfoFlags] as? NSNumber)?.uint32Value ?? 0
        let platform = (values[kSecCodeInfoPlatformIdentifier] as? NSNumber)?.intValue ?? 0
        return SigningFacts(
            identifier: values[kSecCodeInfoIdentifier] as? String,
            teamIdentifier: values[kSecCodeInfoTeamIdentifier] as? String,
            isPlatformBinary: platform != 0,
            isAdHoc: flags & SecCodeSignatureFlags.adhoc.rawValue != 0,
            appleAnchor: appleAnchor(of: guest)
        )
    }

    /// Checks the running code's own validity, and then, if it passed, the requirement
    /// `AppleAnchorCheck.requirementText`. The requirement text is a constant, never built from anything read.
    private static func appleAnchor(of guest: SecCode) -> AppleAnchorCheck {
        let validity = SecCodeCheckValidity(guest, [], nil)
        guard validity == errSecSuccess else {
            return AppleAnchorCheck(validity: validity, requirement: nil)
        }
        var requirement: SecRequirement?
        let created = SecRequirementCreateWithString(AppleAnchorCheck.requirementText as CFString, [], &requirement)
        guard created == errSecSuccess, let requirement else {
            return AppleAnchorCheck(validity: validity, requirement: created == errSecSuccess ? nil : created)
        }
        return AppleAnchorCheck(validity: validity, requirement: SecCodeCheckValidity(guest, [], requirement))
    }

    private static func failure(errno code: Int32) -> ReadFailure {
        switch code {
        case ESRCH: .noSuchProcess
        case EPERM, EACCES: .notPermitted
        case 0: .other(EINVAL)
        default: .other(code)
        }
    }

    /// The Security framework reports a missing process as `errSecCSNoSuchCode`, or as a system error number
    /// plus 100000 (`kPOSIXErrorESRCH` and the others, declared in CoreServices' `MacErrors.h`).
    private static func failure(status: OSStatus) -> ReadFailure {
        switch Int(status) {
        case Int(errSecCSNoSuchCode), kPOSIXErrorESRCH: .noSuchProcess
        case kPOSIXErrorEPERM, kPOSIXErrorEACCES: .notPermitted
        default: .other(status)
        }
    }
}
