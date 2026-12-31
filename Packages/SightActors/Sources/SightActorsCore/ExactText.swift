// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Text that is equal to other text only byte for byte.
///
/// Swift's `==` on `String` treats canonically equivalent text as equal: the Kelvin sign (U+212A) equals the letter
/// `K`. A lookup keyed on this type never does, and hashing reads the same bytes. Both sides of a registry lookup
/// are ASCII anyway; this makes the comparison exact even if that check were ever lost.
struct ExactText: Hashable, Sendable {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    static func == (lhs: ExactText, rhs: ExactText) -> Bool {
        lhs.text.utf8.elementsEqual(rhs.text.utf8)
    }

    func hash(into hasher: inout Hasher) {
        for byte in text.utf8 {
            hasher.combine(byte)
        }
        // 0xFF never occurs in UTF-8, so it marks the end of one text among several.
        hasher.combine(UInt8(0xFF))
    }
}

/// A team and signing identifier together, compared byte for byte.
struct SignatureKey: Hashable, Sendable {
    let team: ExactText
    let signingIdentifier: ExactText
}

extension SignatureKey {
    init(_ team: ObservedString, _ signingIdentifier: ObservedString) {
        self.init(team: ExactText(team.untrusted), signingIdentifier: ExactText(signingIdentifier.untrusted))
    }
}
