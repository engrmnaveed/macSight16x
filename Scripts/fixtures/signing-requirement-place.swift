// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for Scripts/check-signing.swift, read as the product's one place that may make a requirement
// (AppleAnchorCheck.swift). The check fails unless it reports exactly the lines marked `expect` below. This file is
// never built: no target or package includes Scripts/. The first call is the one allowed form and must pass.

import Foundation
import Security

func requirements(_ text: String, _ other: String) {
    var req: SecRequirement?
    _ = SecRequirementCreateWithString("anchor apple generic" as CFString, [], &req)
    _ = SecRequirementCreateWithString("anchor apple generic" as CFString, [], &req) // expect: requirement-second-call
    _ = SecRequirementCreateWithString(text as CFString, [], &req) // expect: requirement-not-literal
    _ = SecRequirementCreateWithString( // expect: requirement-not-literal
        "anchor apple generic \(other)" as CFString, [], &req
    )
    _ = SecRequirementCreateWithString("anchor apple" as CFString, [], &req) // expect: requirement-not-literal
    _ = SecRequirementCreateWithString( // expect: requirement-not-literal
        #"anchor apple generic"# as CFString, [], &req
    )
    _ = SecRequirementCreateWithString( // expect: requirement-not-literal
        ("anchor apple generic" + other) as CFString, [], &req
    )
    _ = SecRequirementCreateWithString( // expect: requirement-not-literal
        "anchor apple generic" + other as CFString, [], &req
    )
}
