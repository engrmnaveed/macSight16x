// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for Scripts/check-signing.swift, read as the product's one place that may make a requirement and
// check a signature's validity (AppleAnchorCheck.swift). The check fails unless it reports exactly the lines marked
// `expect` below. This file is never built: no target or package includes Scripts/. The first call of each kind is the
// one allowed form and must pass.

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
    _ = SecRequirementCreateWithString("anchor apple" as CFString, [], &req)
    _ = SecRequirementCreateWithString("anchor apple" as CFString, [], &req) // expect: requirement-second-call
    _ = SecRequirementCreateWithString("anchor trusted" as CFString, [], &req) // expect: requirement-not-literal
    _ = SecRequirementCreateWithString("anchor apple gen" as CFString, [], &req) // expect: requirement-not-literal
    _ = SecRequirementCreateWithString("!anchor apple" as CFString, [], &req) // expect: requirement-not-literal
    _ = SecRequirementCreateWithString( // expect: requirement-not-literal
        "anchor apple\(other)" as CFString, [], &req
    )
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

typealias ValidityCall = (SecCode, SecCSFlags, SecRequirement) -> OSStatus
typealias ValidityCall = (SecCode, SecCSFlags, SecRequirement?) -> OSStatus // expect: validity-unchecked

func validity(
    of guest: SecCode,
    requirement: SecRequirement,
    checkValidity: ValidityCall = SecCodeCheckValidity
) -> [OSStatus] {
    [
        checkValidity(guest, [.noNetworkAccess], requirement),
        checkValidity(guest, [], requirement), // expect: validity-unchecked
        checkValidity(guest, [.noNetworkAccess], nil), // expect: validity-unchecked
        checkValidity(guest, [.noNetworkAccess, .considerExpiration], requirement), // expect: validity-unchecked
        SecCodeCheckValidity(guest, [.noNetworkAccess], requirement), // expect: validity-second-use
        SecCodeCheckValidity(guest, [], requirement), // expect: validity-unchecked
        SecCodeCheckValidity(guest, [.noNetworkAccess], nil), // expect: validity-unchecked
        SecCodeCheckValidityWithErrors(guest, [.noNetworkAccess], requirement, nil), // expect: validity-unchecked
    ]
}

typealias FileValidityCall = (SecStaticCode, SecCSFlags, SecRequirement) -> OSStatus
typealias FileValidityCall = (SecStaticCode, SecCSFlags, SecRequirement?) -> OSStatus // expect: validity-unchecked

func fileValidity(
    of code: SecStaticCode,
    requirement: SecRequirement,
    checkFileValidity: FileValidityCall = SecStaticCodeCheckValidity
) -> [OSStatus] {
    [
        checkFileValidity(code, [.noNetworkAccess, ownProgramOnly], requirement),
        checkFileValidity(code, [.noNetworkAccess, strict], requirement),
        checkFileValidity(code, [.noNetworkAccess], requirement), // expect: validity-unchecked
        checkFileValidity(code, [ownProgramOnly], requirement), // expect: validity-unchecked
        checkFileValidity(code, [strict], requirement), // expect: validity-unchecked
        checkFileValidity(code, [.noNetworkAccess, ownProgramOnly, strict], requirement), // expect: validity-unchecked
        checkFileValidity(code, [.noNetworkAccess, loose], requirement), // expect: validity-unchecked
        checkValidity(code, [.noNetworkAccess, ownProgramOnly], requirement), // expect: validity-unchecked
        checkValidity(code, [.noNetworkAccess, strict], requirement), // expect: validity-unchecked
        checkFileValidity(code, [], requirement), // expect: validity-unchecked
        checkFileValidity(code, [.noNetworkAccess, ownProgramOnly], nil), // expect: validity-unchecked
        SecStaticCodeCheckValidity(code, [.noNetworkAccess, strict], requirement), // expect: validity-second-use
        SecStaticCodeCheckValidity(code, [.noNetworkAccess], requirement), // expect: validity-unchecked
        SecStaticCodeCheckValidity(code, [], requirement), // expect: validity-unchecked
        SecStaticCodeCheckValidityWithErrors(code, [], requirement, nil), // expect: validity-unchecked
    ]
}

let loose: (SecCode, SecCSFlags, SecRequirement?) -> OSStatus = SecCodeCheckValidity // expect: validity-unchecked

let other: ValidityCall = SecStaticCodeCheckValidity // expect: validity-unchecked
