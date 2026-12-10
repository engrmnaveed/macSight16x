// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for Scripts/check-signing.swift, read as a file that may make no requirement and check no
// signature's validity. The check fails unless it reports exactly the lines marked `expect` below. This file is never
// built: no target or package includes Scripts/. Unmarked lines must pass: names in comments and strings, and other
// names that only contain the call's.

import Foundation
import Security

func requirements(_ text: String) {
    var req: SecRequirement?
    _ = SecRequirementCreateWithString("anchor apple generic" as CFString, [], &req) // expect: requirement-elsewhere
    _ = SecRequirementCreateWithString(text as CFString, [], &req) // expect: requirement-elsewhere
    let make = SecRequirementCreateWithString // expect: requirement-elsewhere
    var errors: Unmanaged<CFError>?
    _ = SecRequirementCreateWithStringAndErrors( // expect: requirement-other-api
        text as CFString, [], &errors, &req
    )
    _ = SecRequirementCreateWithData(Data() as CFData, [], &req) // expect: requirement-other-api
    _ = make
    // SecRequirementCreateWithString(text as CFString, [], &req)
    /* SecRequirementCreateWithData(data, [], &req) */
    let message = "SecRequirementCreateWithString is refused here"
    let notSecRequirementCreateWithString = message
    _ = notSecRequirementCreateWithString
}

func validity(_ code: SecCode, _ requirement: SecRequirement) {
    var designated: SecRequirement?
    _ = SecCodeCopyDesignatedRequirement(code, [], &designated) // expect: requirement-other-api
    _ = SecCodeCheckValidity(code, [.noNetworkAccess], requirement) // expect: validity-elsewhere
    _ = SecCodeCheckValidity(code, [], nil) // expect: validity-elsewhere
    let check = SecCodeCheckValidity // expect: validity-elsewhere
    _ = check
    var errors: Unmanaged<CFError>?
    _ = SecCodeCheckValidityWithErrors(code, [], requirement, &errors) // expect: validity-elsewhere
    var file: SecStaticCode?
    _ = SecCodeCopyStaticCode(code, [], &file)
    if let file {
        _ = SecStaticCodeCheckValidity(file, [], requirement) // expect: validity-elsewhere
    }
    // SecCodeCheckValidity(code, [], nil)
    let words = "SecCodeCheckValidity in a string is not a call"
    _ = words
}
