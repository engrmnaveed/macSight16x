// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for Scripts/check-signing.swift, read as a file that may make no requirement. The check fails
// unless it reports exactly the lines marked `expect` below. This file is never built: no target or package includes
// Scripts/. Unmarked lines must pass: names in comments and strings, and other names that only contain the call's.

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
