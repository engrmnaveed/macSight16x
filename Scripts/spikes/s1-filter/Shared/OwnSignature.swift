// SPDX-License-Identifier: Apache-2.0

import Foundation
import Security

/// This process's own signature: its team and signing identifier, read with `SecCodeCopySelf`,
/// `SecCodeCopyStaticCode` and `SecCodeCopySigningInformation` (Security framework, documented).
struct OwnSignature: Sendable, Equatable {
    var team: String?
    var identifier: String?

    /// The signature of the running process. Both values are `nil` when it is unsigned, and the team when it is
    /// signed ad hoc.
    static func read() -> OwnSignature {
        var code: SecCode?
        guard SecCodeCopySelf(SecCSFlags(), &code) == errSecSuccess, let code else {
            return OwnSignature()
        }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, SecCSFlags(), &staticCode) == errSecSuccess, let staticCode else {
            return OwnSignature()
        }
        var information: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(staticCode, flags, &information) == errSecSuccess,
              let values = information as? [String: Any]
        else {
            return OwnSignature()
        }
        return OwnSignature(
            team: values[kSecCodeInfoTeamIdentifier as String] as? String,
            identifier: values[kSecCodeInfoIdentifier as String] as? String
        )
    }
}
