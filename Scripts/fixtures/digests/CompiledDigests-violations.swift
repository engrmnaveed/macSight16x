// SPDX-License-Identifier: Apache-2.0

// Deliberate mistakes for Scripts/check-digests.swift, which reads this file as it reads the real list. It is never
// built. Each entry that must be reported has `// expect: <rule>` on the line where it starts; the check fails unless
// it reports exactly those. The files named are beside this one. project-violations.yml, beside it, is read together
// with this list: which of its files have no entry depends on the entries here.

enum CompiledDigestsViolations {
    // Right: the digest of data.txt. Nothing to report.
    static let right = CompiledDigest(
        file: "Scripts/fixtures/digests/data.txt",
        sha256: "bcd7a25602e407790d45cc331cd29f29c46207f794ed42bd208654a24d0cea38"
    )

    /// The digest of data.txt, written for other.txt.
    static let differs = CompiledDigest( // expect: digest-differs
        file: "Scripts/fixtures/digests/other.txt",
        sha256: "bcd7a25602e407790d45cc331cd29f29c46207f794ed42bd208654a24d0cea38"
    )

    /// third.txt's digest in upper case, as some tools print it.
    static let upperCase = CompiledDigest( // expect: digest-not-hex
        file: "Scripts/fixtures/digests/third.txt",
        sha256: "AFDAEA37F71300615C255CA5E824CC81D7965960E14D16A087303B3815047D58"
    )

    /// A file that does not exist.
    static let missing = CompiledDigest( // expect: digest-file-missing
        file: "Scripts/fixtures/digests/absent.txt",
        sha256: "bcd7a25602e407790d45cc331cd29f29c46207f794ed42bd208654a24d0cea38"
    )

    /// A path that climbs out of its folder and back.
    static let climbs = CompiledDigest( // expect: digest-file-missing
        file: "Scripts/fixtures/digests/../digests/data.txt",
        sha256: "bcd7a25602e407790d45cc331cd29f29c46207f794ed42bd208654a24d0cea38"
    )

    /// A real file with its right digest, outside the folder this list may name.
    static let outside = CompiledDigest( // expect: digest-file-missing
        file: "Resources/Registry/agents.json",
        sha256: "07136a4dc82d6e568f06ba8038f5b3691865f820132ba20b8111a9b6d2e9c34f"
    )

    /// data.txt a second time, with its right digest.
    static let repeated = CompiledDigest( // expect: digest-file-repeated
        file: "Scripts/fixtures/digests/data.txt",
        sha256: "bcd7a25602e407790d45cc331cd29f29c46207f794ed42bd208654a24d0cea38"
    )

    // Entries the check cannot read, so it cannot check them: a value that is not plain text, and the two values in
    // the other order.
    static let fromName = CompiledDigest(file: dataPath, sha256: "f7819e056c") // expect: digest-entry-unreadable
    static let swapped = CompiledDigest( // expect: digest-entry-unreadable
        sha256: "afdaea37f71300615c255ca5e824cc81d7965960e14d16a087303b3815047d58",
        file: "Scripts/fixtures/digests/third.txt"
    )

    // These mentions are written the way the formatter and the linter would change, on purpose.
    // swiftformat:disable docComments redundantInit spaceAroundParens
    // swiftlint:disable no_space_in_method_call

    // Mentions of the type that are not written as an entry, so the check cannot read them as one. Each is reported on
    // the line where the name is.
    static let initCall = CompiledDigest.init( // expect: digest-entry-unreadable
        file: "Scripts/fixtures/digests/data.txt",
        sha256: "bcd7a25602e407790d45cc331cd29f29c46207f794ed42bd208654a24d0cea38"
    )
    static let spaced = CompiledDigest ( // expect: digest-entry-unreadable
        file: "Scripts/fixtures/digests/data.txt",
        sha256: "bcd7a25602e407790d45cc331cd29f29c46207f794ed42bd208654a24d0cea38"
    )
    typealias Entry = CompiledDigest // expect: digest-entry-unreadable
    static let annotated: [CompiledDigest] = [right] // expect: digest-entry-unreadable

    // Not mentions, so none is reported: the type's own declaration, the name in comments and in strings of either
    // kind, a block comment that holds an entry for a file that has none (it would hide that, if it counted), and a
    // name that only begins or ends with the type's name, as the plural does, or `OldCompiledDigest` another type.
    struct CompiledDigest {}
    static let text = "CompiledDigest.init( is only text here"
    static let note = """
    CompiledDigest(file: "Scripts/fixtures/digests/unlisted.txt", sha256: "only text here")
    """
    /* CompiledDigest(file: "Scripts/fixtures/digests/unlisted.txt", sha256: "only a comment here") */
    /* A block comment /* that holds another */ and then CompiledDigest.init( in the first one */
    static let plural = CompiledDigests.agents
    static let other = OldCompiledDigest.init(file: "Scripts/fixtures/digests/data.txt")

    // Files that are symbolic links. Each has the right digest for what it leads to, and is refused all the same.

    /// linked.txt leads to data.txt.
    static let linked = CompiledDigest( // expect: digest-file-symlink
        file: "Scripts/fixtures/digests/linked.txt",
        sha256: "bcd7a25602e407790d45cc331cd29f29c46207f794ed42bd208654a24d0cea38"
    )

    /// linkeddir leads to the folder beside it, so the file in it is under a link.
    static let linkedFolder = CompiledDigest( // expect: digest-file-symlink
        file: "Scripts/fixtures/digests/linkeddir/inside.txt",
        sha256: "4145446ebc66f55ba0d7652d80af02ade8703cb0042e45538d286f594f70208d"
    )

    // swiftlint:enable no_space_in_method_call
    // swiftformat:enable docComments redundantInit spaceAroundParens
}
