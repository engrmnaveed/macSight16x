// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The rules for each kind of text in a registry file. Every rule reads bytes or scalars; none builds a pattern.
enum RegistryText {
    /// The placeholder for a value not yet read from a real installation.
    static let placeholder = Array("VERIFY".utf8)

    /// Whether the text contains the placeholder, byte for byte.
    static func hasPlaceholder(_ text: String) -> Bool {
        let bytes = Array(text.utf8)
        guard bytes.count >= placeholder.count else { return false }
        for start in 0 ... bytes.count - placeholder.count
            where bytes[start ..< start + placeholder.count].elementsEqual(placeholder)
        {
            return true
        }
        return false
    }

    /// An agent key: 1 to 64 bytes of `a` to `z`, `0` to `9` and `-`.
    static func isKey(_ text: String) -> Bool {
        (1 ... RegistryLimits.keyBytes).contains(text.utf8.count)
            && text.utf8.allSatisfy { isLowerLetter($0) || isDigit($0) || $0 == hyphen }
    }

    /// A name or vendor: 1 to 64 UTF-8 bytes that a reader sees as written. Refused are a space at either end, a
    /// combining mark at the start (it would attach to whatever is drawn before the name) and any character that
    /// may be drawn as nothing or as something else:
    ///
    /// - control, format (direction marks and overrides, joiners), line and paragraph separator and private-use
    ///   characters (a font may draw one as anything, such as a company's logo), and noncharacters;
    /// - default-ignorable characters: the ones Unicode says a renderer may leave out, such as the Hangul fillers,
    ///   the variation selectors and the combining grapheme joiner. Some are letters or marks, not format
    ///   characters, so the category alone does not catch them;
    /// - any character newer than `newestUnicode`, or not assigned at all: one with no Unicode age.
    ///
    /// That is a list of kinds of character, not a promise that no name is drawn blank: a few assigned characters
    /// draw as blank (the Braille blank, U+2800) and are not on it. A reviewer reads every name.
    static func isDisplayText(_ text: String) -> Bool {
        guard (1 ... RegistryLimits.displayBytes).contains(text.utf8.count),
              let first = text.unicodeScalars.first, let last = text.unicodeScalars.last,
              !first.properties.isWhitespace, !last.properties.isWhitespace, !isMark(first)
        else { return false }
        return text.unicodeScalars.allSatisfy(isShown)
    }

    /// Whether a scalar is a combining mark: nonspacing, spacing or enclosing.
    private static func isMark(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .nonspacingMark, .spacingMark, .enclosingMark: true
        default: false
        }
    }

    /// The newest Unicode version a character in a name or vendor may come from.
    ///
    /// Whether a character is assigned depends on the Unicode tables of the system that reads the file: a character
    /// newer than those tables has no age there. Refusing every character newer than one fixed version, no later than
    /// the tables of the oldest macOS Sight runs on, makes a name mean the same on every supported system. macOS 26's
    /// tables are at least 15.0 (**Verify** on the test Mac, actors-and-agents §3).
    static let newestUnicode: Unicode.Version = (major: 15, minor: 0)

    /// Whether a scalar may be part of a name: none of the kinds `isDisplayText` lists. A noncharacter has an age
    /// (U+FFFF is from Unicode 1.1), so only its own test refuses it.
    private static func isShown(_ scalar: Unicode.Scalar) -> Bool {
        let properties = scalar.properties
        guard let age = properties.age, (age.major, age.minor) <= (newestUnicode.major, newestUnicode.minor),
              !properties.isDefaultIgnorableCodePoint, !properties.isNoncharacterCodePoint
        else { return false }
        switch properties.generalCategory {
        case .control, .format, .lineSeparator, .paragraphSeparator, .privateUse, .surrogate: return false
        default: return true
        }
    }

    /// A team identifier: exactly ten upper-case letters and digits, as Apple issues them.
    static func isTeam(_ text: String) -> Bool {
        text.utf8.count == 10 && text.utf8.allSatisfy { isUpperLetter($0) || isDigit($0) }
    }

    /// A signing identifier: letters, digits, `.`, `-` and `_`, at least one.
    static func isSigningIdentifier(_ text: String) -> Bool {
        !text.isEmpty && text.utf8.allSatisfy { byte in
            isUpperLetter(byte) || isLowerLetter(byte) || isDigit(byte) || byte == dot || byte == hyphen
                || byte == underscore
        }
    }

    /// A path rule's folder: absolute, printable ASCII, not `/` itself, with no empty, `.` or `..` component, so no
    /// `/` at the end, and no component that starts or ends with a space, so no space at the end either. Such a
    /// space would match, since a path is compared byte for byte, but a reviewer reading the file could miss it.
    static func isFolder(_ text: String) -> Bool {
        guard text.utf8.first == slash, text.utf8.count > 1, text.utf8.allSatisfy(isPrintable) else { return false }
        return components(of: text).allSatisfy { part in
            !part.isEmpty && !part.elementsEqual([dot]) && !part.elementsEqual([dot, dot]) && part.first != space
                && part.last != space
        }
    }

    /// A path rule's file name: printable ASCII with no `/`, no space at either end, and not `.` or `..`.
    static func isFileName(_ text: String) -> Bool {
        let bytes = Array(text.utf8)
        return !bytes.isEmpty && bytes.first != space && bytes.last != space
            && bytes.allSatisfy { isPrintable($0) && $0 != slash } && bytes != [dot] && bytes != [dot, dot]
    }

    /// Whether an absolute folder is one macOS owns: under `/System`, `/bin`, `/sbin`, `/usr` other than
    /// `/usr/local`, or `/Library/Apple`. Letter case is ignored, as the Mac's usual volume ignores it.
    static func isSystemFolder(_ text: String) -> Bool {
        let parts = components(of: text).map { lowercased($0) }
        guard let top = parts.first else { return false }
        let second = parts.count > 1 ? parts[1] : nil
        switch top {
        case Array("system".utf8), Array("bin".utf8), Array("sbin".utf8):
            return true
        case Array("usr".utf8):
            return second != Array("local".utf8)
        case Array("library".utf8):
            return second == Array("apple".utf8)
        default:
            return false
        }
    }

    /// The first components of the folders a path rule may not name, in lower case: temporary and variable data
    /// (`/tmp`, `/var`, and `/private`, where they and `/etc` really live), `/etc` and `/dev`, `/cores`, mounted
    /// disks (`/Volumes`), every person's folder (`/Users`: schema 1 has no rule relative to a home folder, so a
    /// path there could only name one account, in a public file, or the folder shared by all), the folders the
    /// automounter fills with home folders and network volumes (`/home`, `/Network`, `/net`) and the folder that
    /// reaches any file by volume and file number (`/.vol`).
    private static let sharedTops: Set<[UInt8]> = Set(
        ["tmp", "var", "private", "etc", "dev", "cores", "volumes", "users", "home", "network", "net", ".vol"]
            .map { Array($0.utf8) }
    )

    /// Whether an absolute folder is under one that every account or any mounted disk can write to, that holds
    /// system data, or that belongs to a person (`sharedTops`). Letter case is ignored, as for `isSystemFolder`.
    ///
    /// This is a list, not a test of who can write where: Sight cannot tell from a registry file who may write to
    /// any other folder, so a path rule is a weaker kind of rule whatever its folder (actors-and-agents §3).
    static func isSharedFolder(_ text: String) -> Bool {
        guard let top = components(of: text).first else { return false }
        return sharedTops.contains(lowercased(top))
    }

    /// Shells, interpreters and launchers that are known: each runs whatever it is given, so a rule naming one would
    /// match any program it runs. Every name in lower case, with no version.
    ///
    /// This is a list of what is known, and it cannot be complete: an interpreter nobody has listed passes, so
    /// review of every entry is the guard that remains (actors-and-agents §3). `Scripts/probe` keeps a list of its
    /// own (`KnownShells`), because it is a package of its own. The two are the same list, and
    /// `InterpreterCases` in the tests and `KnownShellsTests` pin it.
    static let interpreters: Set<[UInt8]> = Set([
        // Shells.
        "sh", "ash", "bash", "zsh", "dash", "ksh", "mksh", "tcsh", "csh", "fish", "nu", "nushell", "pwsh",
        "pwsh-preview", "powershell", "xonsh", "elvish", "yash", "oksh",
        // Interpreters and runtimes.
        "node", "nodejs", "deno", "bun", "tsx", "python", "pythonw", "pypy", "ruby", "perl", "php", "lua", "luajit",
        "tclsh", "wish", "expect", "osascript", "java", "jshell", "rscript", "r", "julia", "swift", "dotnet", "erl",
        "escript", "elixir", "guile", "racket", "sbcl", "awk", "gawk", "electron", "qjs", "jsc", "wasmtime",
        // Launchers, and a program that is many.
        "env", "sudo", "xargs", "nohup", "npx", "bunx", "pipx", "uvx", "busybox",
    ].map { Array($0.utf8) })

    /// Whether a file name is a listed shell, interpreter or launcher, ignoring letter case, in either of two ways.
    ///
    /// - The name is a listed name and then only a version: digits, `.` and `-` (`bash-5.2`).
    /// - The name is a listed name, perhaps a hyphen, a digit, and then anything: `python3.13t` and `python3t`
    ///   (CPython built free-threaded), `python3-intel64` (its universal build), `luajit-2.1.0-beta3`. A name with
    ///   no digit straight after the listed name, such as `python-example`, is a different program.
    static func isInterpreter(_ name: String) -> Bool {
        let bytes = lowercased(Array(name.utf8)[...])
        if let digit = bytes.firstIndex(where: isDigit) {
            var head = bytes[..<digit]
            if head.last == hyphen {
                head.removeLast()
            }
            if interpreters.contains(Array(head)) {
                return true
            }
        }
        var bare = bytes[...]
        while let last = bare.last, isDigit(last) || last == dot || last == hyphen {
            bare.removeLast()
        }
        return interpreters.contains(Array(bare))
    }

    /// A model host: lower-case ASCII labels of letters, digits and inner hyphens, at least two of them, 253 bytes at
    /// most, and a last label that does not start with a digit. No wildcard, port or final dot.
    ///
    /// The last label is refused when it starts with a digit because a URL parser reads a last label that is a
    /// number, or `0x` and hex digits, as the end of an IPv4 address (`127.0.0.1`, `api.0x7f`, `1.2.3.0x4`). That keeps
    /// out those forms of an address; it does not make a host a name for sure. `localhost.localdomain` and a name
    /// that resolves to a local address read, and how model hosts meet the knowledge base is for M2-09.
    static func isHost(_ text: String) -> Bool {
        let bytes = Array(text.utf8)
        guard (1 ... 253).contains(bytes.count) else { return false }
        let labels = bytes.split(separator: dot, omittingEmptySubsequences: false)
        guard labels.count >= 2, let last = labels.last, let start = last.first, !isDigit(start) else { return false }
        return labels.allSatisfy { label in
            (1 ... 63).contains(label.count) && label.first != hyphen && label.last != hyphen
                && label.allSatisfy { isLowerLetter($0) || isDigit($0) || $0 == hyphen }
        }
    }

    /// A path with letter case of ASCII letters ignored, to find two rules that name one file on a volume that
    /// ignores case.
    static func folded(_ text: String) -> [UInt8] {
        lowercased(Array(text.utf8)[...])
    }

    /// Whether observed text can be matched: whole, and ASCII. Anything else matches nothing, so a match is
    /// decided byte for byte and never by Unicode equivalence.
    static func isMatchable(_ text: ObservedString) -> Bool {
        !text.isTruncated && text.untrusted.utf8.allSatisfy { $0 < 0x80 }
    }

    // MARK: Bytes

    private static let slash = UInt8(ascii: "/")
    private static let space = UInt8(ascii: " ")
    private static let dot = UInt8(ascii: ".")
    private static let hyphen = UInt8(ascii: "-")
    private static let underscore = UInt8(ascii: "_")

    private static func isDigit(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "0") ... UInt8(ascii: "9")).contains(byte)
    }

    private static func isLowerLetter(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "a") ... UInt8(ascii: "z")).contains(byte)
    }

    private static func isUpperLetter(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "A") ... UInt8(ascii: "Z")).contains(byte)
    }

    /// Printable ASCII, space included.
    private static func isPrintable(_ byte: UInt8) -> Bool {
        (0x20 ... 0x7E).contains(byte)
    }

    private static func lowercased(_ bytes: some Collection<UInt8>) -> [UInt8] {
        bytes.map { isUpperLetter($0) ? $0 + 0x20 : $0 }
    }

    /// The components of an absolute path, after the first `/`.
    private static func components(of path: String) -> [ArraySlice<UInt8>] {
        Array(path.utf8).dropFirst().split(separator: slash, omittingEmptySubsequences: false)
    }
}
