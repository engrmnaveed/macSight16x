// SPDX-License-Identifier: Apache-2.0

/// The shells, interpreters and launchers the probe knows by file name. A process that runs one has the shell's or
/// interpreter's path, not the path of the program it runs, so a path rule cannot recognize it.
///
/// This is a list of what is known, and it cannot be complete: an interpreter nobody has listed is not flagged.
/// The registry keeps the same list (`RegistryText.interpreters` in `SightActorsCore`) to refuse a path rule that
/// names one. The two are separate packages and share no source, so each has its own copy, and a test in each
/// (`KnownShellsTests` here, `InterpreterCases` there) pins the same names and the same cases.
enum KnownShells {
    /// File names in lower case, without a version number.
    static let names: Set<String> = [
        // Shells.
        "sh", "ash", "bash", "zsh", "dash", "ksh", "mksh", "tcsh", "csh", "fish", "nu", "nushell", "pwsh",
        "pwsh-preview", "powershell", "xonsh", "elvish", "yash", "oksh",
        // Interpreters and runtimes.
        "node", "nodejs", "deno", "bun", "tsx", "python", "pythonw", "pypy", "ruby", "perl", "php", "lua", "luajit",
        "tclsh", "wish", "expect", "osascript", "java", "jshell", "rscript", "r", "julia", "swift", "dotnet", "erl",
        "escript", "elixir", "guile", "racket", "sbcl", "awk", "gawk", "electron", "qjs", "jsc", "wasmtime",
        // Launchers, and a program that is many.
        "env", "sudo", "xargs", "nohup", "npx", "bunx", "pipx", "uvx", "busybox",
    ]

    /// Whether the last component of the path names a known shell, interpreter or launcher. The case of the name is
    /// ignored, and so is what a version adds in either of two ways.
    ///
    /// - The name is a listed name and then only a version: `python3.12`, `ruby3.3`, `bash-5.2`.
    /// - The name is a listed name, perhaps a hyphen, a digit, and then anything: `python3.13t`, `python3t`,
    ///   `python3-intel64`, `luajit-2.1.0-beta3`. A name with no digit straight after the listed name, such as
    ///   `python-example`, is a different program.
    static func isShellOrInterpreter(path: String) -> Bool {
        guard let last = path.split(separator: "/").last else {
            return false
        }
        let name = last.lowercased()
        if let digit = name.unicodeScalars.firstIndex(where: isDigit) {
            var head = String(name.unicodeScalars[..<digit])
            if head.hasSuffix("-") {
                head.removeLast()
            }
            if names.contains(head) {
                return true
            }
        }
        var bare = name
        while let tail = bare.unicodeScalars.last, isDigit(tail) || isVersionSeparator(tail) {
            bare.unicodeScalars.removeLast()
        }
        return names.contains(bare)
    }

    private static func isDigit(_ scalar: Unicode.Scalar) -> Bool {
        scalar.value >= 0x30 && scalar.value <= 0x39
    }

    private static func isVersionSeparator(_ scalar: Unicode.Scalar) -> Bool {
        scalar == "." || scalar == "-"
    }
}
