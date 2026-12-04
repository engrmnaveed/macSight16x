// SPDX-License-Identifier: Apache-2.0

/// Text from bytes the system gave, or `nil` when they are not UTF-8.
///
/// The kernel cuts a process's name at a fixed number of bytes, which can split a character in two, so up to three
/// bytes at the end that only start a character are dropped before giving up.
enum UTF8Text {
    static func decode(_ bytes: some Collection<UInt8>) -> String? {
        let bytes = Array(bytes)
        for cut in 0 ... min(3, bytes.count) {
            if let text = String(validating: bytes.dropLast(cut), as: UTF8.self) {
                return text
            }
        }
        return nil
    }
}
