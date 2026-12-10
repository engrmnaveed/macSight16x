// SPDX-License-Identifier: Apache-2.0

/// The shells and interpreters the probe knows by file name. A process that runs one has the shell's or
/// interpreter's path, not the path of the program it runs, so a path rule cannot recognize it.
enum KnownShells {
    /// File names in lower case, without a version number.
    static let names: Set<String> = [
        // Shells.
        "sh", "bash", "zsh", "fish", "dash", "ksh", "csh", "tcsh", "ash", "nu", "nushell", "elvish", "xonsh",
        "pwsh", "powershell",
        // Interpreters and runtimes.
        "node", "nodejs", "bun", "deno", "tsx", "python", "pypy", "ruby", "perl", "php", "lua", "luajit",
        "java", "osascript", "tclsh", "rscript", "julia", "dotnet",
    ]

    /// Whether the last component of the path names a known shell or interpreter. The case of the name is
    /// ignored, and so is a version at its end: `python3.12`, `ruby3.3`, `bash-5.2`.
    static func isShellOrInterpreter(path: String) -> Bool {
        guard let last = path.split(separator: "/").last else {
            return false
        }
        var name = last.lowercased()
        while let tail = name.unicodeScalars.last, isVersionCharacter(tail) {
            name.unicodeScalars.removeLast()
        }
        return names.contains(name)
    }

    private static func isVersionCharacter(_ scalar: Unicode.Scalar) -> Bool {
        (scalar.value >= 0x30 && scalar.value <= 0x39) || scalar == "." || scalar == "-"
    }
}
