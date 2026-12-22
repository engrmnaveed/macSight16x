// SPDX-License-Identifier: Apache-2.0

import SightCore

/// The rules for each kind of text in a registry file. Every rule reads bytes or scalars; none builds a pattern.
enum RegistryText {
    /// Whether the text contains the placeholder `VERIFY`, byte for byte: the rule every kind of data file shares
    /// (`DataFileText.hasPlaceholder` in SightCore).
    static func hasPlaceholder(_ text: String) -> Bool {
        DataFileText.hasPlaceholder(text)
    }

    /// An agent key: 1 to 64 bytes of `a` to `z`, `0` to `9` and `-`. The rule for keys every kind of data file
    /// shares (`DataFileText.isKey` in SightCore), with the registry's length.
    static func isKey(_ text: String) -> Bool {
        DataFileText.isKey(text, maximumBytes: RegistryLimits.keyBytes)
    }

    /// A name or vendor: 1 to 64 UTF-8 bytes that a reader sees as written, by the rule for text shown to people that
    /// every kind of data file shares (`DataFileText.isDisplayText` in SightCore), with the registry's length. No
    /// character newer than Unicode 15.0 (`DataFileText.newestUnicode`) is allowed.
    static func isDisplayText(_ text: String) -> Bool {
        DataFileText.isDisplayText(text, maximumBytes: RegistryLimits.displayBytes)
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
    static let interpreters: Set<[UInt8]> = shells.union(runtimes).union(launchers)

    /// The shells of `interpreters`.
    static let shells: Set<[UInt8]> = Set([
        "sh", "ash", "bash", "zsh", "dash", "ksh", "mksh", "tcsh", "csh", "fish", "nu", "nushell", "pwsh",
        "pwsh-preview", "powershell", "xonsh", "elvish", "yash", "oksh",
    ].map { Array($0.utf8) })

    /// The interpreters and runtimes of `interpreters`.
    static let runtimes: Set<[UInt8]> = Set([
        "node", "nodejs", "deno", "bun", "tsx", "python", "pythonw", "pypy", "ruby", "perl", "php", "lua", "luajit",
        "tclsh", "wish", "expect", "osascript", "java", "jshell", "rscript", "r", "julia", "swift", "dotnet", "erl",
        "escript", "elixir", "guile", "racket", "sbcl", "awk", "gawk", "electron", "qjs", "jsc", "wasmtime",
    ].map { Array($0.utf8) })

    /// The launchers of `interpreters`, and a program that is many.
    static let launchers: Set<[UInt8]> = Set([
        "env", "sudo", "xargs", "nohup", "npx", "bunx", "pipx", "uvx", "busybox",
    ].map { Array($0.utf8) })

    /// Whether a file name is a listed shell, interpreter or launcher (`listedName(in:)`).
    static func isInterpreter(_ name: String) -> Bool {
        listedName(in: Array(name.utf8)) != nil
    }

    /// The listed shell, interpreter or launcher a file name stands for, as it is listed, or `nil` if it stands for
    /// none. Letter case is ignored, and so is what a version adds, in either of two ways.
    ///
    /// - The name is a listed name and then only a version: digits, `.` and `-` (`bash-5.2`).
    /// - The name is a listed name, perhaps a hyphen, a digit, and then anything: `python3.13t` and `python3t`
    ///   (CPython built free-threaded), `python3-intel64` (its universal build), `luajit-2.1.0-beta3`. A name with
    ///   no digit straight after the listed name, such as `python-example`, is a different program.
    static func listedName(in name: [UInt8]) -> [UInt8]? {
        let bytes = lowercased(name[...])
        if let digit = bytes.firstIndex(where: isDigit) {
            var head = bytes[..<digit]
            if head.last == hyphen {
                head.removeLast()
            }
            if interpreters.contains(Array(head)) {
                return Array(head)
            }
        }
        var bare = bytes[...]
        while let last = bare.last, isDigit(last) || last == dot || last == hyphen {
            bare.removeLast()
        }
        return interpreters.contains(Array(bare)) ? Array(bare) : nil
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
