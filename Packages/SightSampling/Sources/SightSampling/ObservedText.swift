// SPDX-License-Identifier: Apache-2.0

import SightCore

/// Text the system gave as bytes, as an untrusted fact: UTF-8 or not known.
///
/// Observed text is decoded as UTF-8 and wrapped in `ObservedString`, which cuts it at 4,096 bytes; bytes that are not
/// UTF-8, or no bytes at all, are `notReported`. It is used only for exact comparison, never parsed.
package enum ObservedText {
    /// How many bytes of a short name every call gives. The kernel keeps 16 (`MAXCOMLEN` in `<sys/param.h>`), and
    /// `sysctl` gives all 16, but the `proc_pidinfo` records give at most 15 (seen on a development Mac): every short
    /// name is cut to 15 bytes, so that two records of one process compare equal whichever calls gave them.
    package static let shortNameLimit = 15

    /// A path, which the system gives whole: valid UTF-8 or not known.
    static func path(_ bytes: [UInt8]) -> Observed<ObservedString> {
        guard !bytes.isEmpty, let text = String(validating: bytes, as: UTF8.self) else {
            return .unknown(.notReported)
        }
        return .known(ObservedString(text))
    }

    /// A short name, at most `shortNameLimit` bytes. A name that long may have been cut, which can split a character
    /// in two, so up to three bytes at its end are dropped before it is given up as not UTF-8 (the rule the vitals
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
