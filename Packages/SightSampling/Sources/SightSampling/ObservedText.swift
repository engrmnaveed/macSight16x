// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Text the system gave as bytes, as an untrusted fact: UTF-8 or not known.
///
/// Observed text is decoded as UTF-8 and wrapped in `ObservedString`, which cuts it at 4,096 bytes; bytes that are not
/// UTF-8, or no bytes at all, are `notReported`. It is used only for exact comparison, never parsed.
enum ObservedText {
    /// How many bytes of a short name the kernel keeps (`MAXCOMLEN` in `<sys/param.h>`).
    static let shortNameLimit = 16

    /// A path, which the system gives whole: valid UTF-8 or not known.
    static func path(_ bytes: [UInt8]) -> Observed<ObservedString> {
        guard !bytes.isEmpty, let text = String(validating: bytes, as: UTF8.self) else {
            return .unknown(.notReported)
        }
        return .known(ObservedString(text))
    }

    /// A short name. The kernel cuts it at `shortNameLimit` bytes, which can split a character in two, so in a name
    /// that long up to three bytes at the end are dropped before it is given up as not UTF-8 (the rule the vitals
    /// process reader uses for the same field). A shorter name was not cut, and is valid UTF-8 or not known.
    static func name(_ bytes: [UInt8]) -> Observed<ObservedString> {
        let cuts = bytes.count >= shortNameLimit ? min(3, bytes.count) : 0
        for cut in 0 ... cuts {
            let kept = bytes.dropLast(cut)
            if !kept.isEmpty, let text = String(validating: kept, as: UTF8.self) {
                return .known(ObservedString(text))
            }
        }
        return .unknown(.notReported)
    }
}
