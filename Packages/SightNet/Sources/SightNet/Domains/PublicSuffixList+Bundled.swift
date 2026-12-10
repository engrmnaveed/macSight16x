// SPDX-License-Identifier: Apache-2.0

// The bundled copy of the public suffix list, `Resources/Registry/public_suffix_list.dat`, pinned by its digest.
// When the file is updated (destinations.md §1.5), these three values change with it in the same pull request. A
// test reads the file from the checkout and checks all three.

public extension PublicSuffixList {
    /// The SHA-256 digest of the bundled list's bytes. The bundled list is refused unless its digest is this one.
    static let bundledSHA256: [UInt8] = [
        0x72, 0x20, 0x81, 0xD7, 0x5D, 0x49, 0x9E, 0x0D, 0xDA, 0x09, 0x4D, 0x86, 0x34, 0x2F, 0x74, 0x56,
        0xBE, 0xF8, 0xFA, 0xC9, 0x25, 0x85, 0xCE, 0x8C, 0x69, 0xD3, 0x4D, 0x3E, 0xF3, 0x9C, 0xA3, 0xFC,
    ]

    /// The version line of the bundled list, as the publisher wrote it.
    static let bundledVersion: StaticString = "2026-12-08_20-45-04_UTC"

    /// The commit line of the bundled list, as the publisher wrote it.
    static let bundledCommit: StaticString = "46320cb23b6d1c992705ca025e47ff1ec3e2e3a5"
}
