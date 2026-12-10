// SPDX-License-Identifier: Apache-2.0

@testable import ProbeKit
import Security
import Testing

struct AppleAnchorCheckTests {
    @Test func `the requirement is the fixed text`() {
        #expect(AppleAnchorCheck.requirementText == "anchor apple generic")
    }

    @Test func `a valid signature that meets the requirement is anchored`() {
        #expect(AppleAnchorCheck(validity: errSecSuccess, requirement: errSecSuccess) == .validAndAnchored)
    }

    @Test func `a valid signature that fails the requirement is valid and not anchored`() {
        #expect(AppleAnchorCheck(validity: errSecSuccess, requirement: errSecCSReqFailed) == .validNotAnchored)
    }

    @Test func `a valid signature whose requirement check did not run is not checked`() {
        #expect(AppleAnchorCheck(validity: errSecSuccess, requirement: nil) == .couldNotBeChecked(status: nil))
        #expect(
            AppleAnchorCheck(validity: errSecSuccess, requirement: errSecCSInternalError)
                == .couldNotBeChecked(status: errSecCSInternalError)
        )
    }

    private static let signatureFailures: [OSStatus] = [
        errSecCSUnsigned, errSecCSSignatureFailed, errSecCSSignatureUnsupported, errSecCSSignatureInvalid,
        errSecCSBadObjectFormat, errSecCSBadBundleFormat, errSecCSBadDictionaryFormat, errSecCSInfoPlistFailed,
        errSecCSResourcesNotSealed, errSecCSResourcesNotFound, errSecCSResourcesInvalid, errSecCSBadResource,
        errSecCSResourceRulesInvalid, errSecCSResourceDirectoryFailed, errSecCSNoMainExecutable,
        errSecCSUnsignedNestedCode, errSecCSBadNestedCode, errSecCSStaticCodeChanged, errSecCSGuestInvalid,
    ]

    @Test(arguments: signatureFailures)
    func `a signature that fails to validate is invalid, with the system's status`(status: OSStatus) {
        #expect(AppleAnchorCheck(validity: status, requirement: nil) == .invalid(status: status))
    }

    private static let notAnAnswer: [OSStatus] = [
        errSecCSNoSuchCode, errSecCSNotSupported, errSecCSSignatureNotVerifiable, errSecCSDBDenied,
        errSecCSInternalError, errSecCSInvalidFlags, errSecCSStaticCodeNotFound, errSecParam, -1,
    ]

    @Test(arguments: notAnAnswer)
    func `a failure that says nothing about the signature is not a verdict on it`(status: OSStatus) {
        #expect(AppleAnchorCheck(validity: status, requirement: nil) == .couldNotBeChecked(status: status))
    }

    @Test func `the requirement result is ignored when the signature itself failed`() {
        #expect(
            AppleAnchorCheck(validity: errSecCSSignatureFailed, requirement: errSecSuccess)
                == .invalid(status: errSecCSSignatureFailed)
        )
    }
}
