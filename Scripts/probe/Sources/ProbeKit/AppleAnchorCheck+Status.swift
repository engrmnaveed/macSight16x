// SPDX-License-Identifier: Apache-2.0

import Security

extension AppleAnchorCheck {
    /// The statuses `SecCodeCheckValidity` returns when the code's signature itself fails: none, damaged,
    /// or no longer matching what is running. Declared in `CSCommon.h`. Any other failure means the check
    /// did not run to an answer, which is not the same as a bad signature.
    static let invalidSignatureStatuses: Set<OSStatus> = [
        errSecCSUnsigned, errSecCSSignatureFailed, errSecCSSignatureUnsupported, errSecCSSignatureInvalid,
        errSecCSBadObjectFormat, errSecCSBadBundleFormat, errSecCSBadDictionaryFormat, errSecCSInfoPlistFailed,
        errSecCSResourcesNotSealed, errSecCSResourcesNotFound, errSecCSResourcesInvalid, errSecCSBadResource,
        errSecCSResourceRulesInvalid, errSecCSResourceDirectoryFailed, errSecCSNoMainExecutable,
        errSecCSUnsignedNestedCode, errSecCSBadNestedCode, errSecCSStaticCodeChanged, errSecCSGuestInvalid,
    ]

    /// Reads the answers of the two checks the probe makes: first the code's own validity (no requirement),
    /// then, only if that passed, the requirement `requirementText`.
    init(validity: OSStatus, requirement: OSStatus?) {
        guard validity == errSecSuccess else {
            self = Self.invalidSignatureStatuses.contains(validity)
                ? .invalid(status: validity)
                : .couldNotBeChecked(status: validity)
            return
        }
        guard let requirement else {
            self = .couldNotBeChecked(status: nil)
            return
        }
        switch requirement {
        case errSecSuccess: self = .validAndAnchored
        case errSecCSReqFailed: self = .validNotAnchored
        default: self = .couldNotBeChecked(status: requirement)
        }
    }
}
