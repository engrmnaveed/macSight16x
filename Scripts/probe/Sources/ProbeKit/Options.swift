// SPDX-License-Identifier: Apache-2.0

/// What the person asked for on the command line.
struct Options: Equatable {
    /// The process ids to point the probe at, in the order given, without repeats.
    var pointedAt: [Int32] = []
    /// Whether to include the chain above each process.
    var includesAncestors = false
    /// Whether to print JSON instead of text.
    var json = false

    /// What reading the command line came to.
    enum Parsed: Equatable {
        case help
        case run(Options)
        /// The command line cannot be used; the text says why.
        case invalid(String)
    }

    /// Reads the arguments after the program's name. A process id is a plain decimal number. Ids 0 and 1 are
    /// refused: `launchd` is the parent of nearly everything, so pointing at it would list the whole Mac.
    static func parse(_ arguments: [String]) -> Parsed {
        var options = Options()
        for argument in arguments {
            switch argument {
            case "--help", "-h":
                return .help
            case "--ancestors":
                options.includesAncestors = true
            case "--json":
                options.json = true
            default:
                if let failure = options.add(argument) {
                    return .invalid(failure)
                }
            }
        }
        if options.pointedAt.isEmpty {
            return .invalid("name at least one process id")
        }
        if options.pointedAt.count > Limits.pointedAtProcesses {
            return .invalid("name at most \(Limits.pointedAtProcesses) process ids")
        }
        return .run(options)
    }

    /// Adds a process id, or says why the argument is not one.
    private mutating func add(_ argument: String) -> String? {
        if argument.hasPrefix("-") {
            return "unknown option \(Self.quoted(argument))"
        }
        guard let pid = Self.processID(argument) else {
            return "\(Self.quoted(argument)) is not a process id"
        }
        guard pid > 1 else {
            return "process id \(pid) is not accepted: it is the kernel or launchd, and pointing at it would list "
                + "every process"
        }
        if !pointedAt.contains(pid) {
            pointedAt.append(pid)
        }
        return nil
    }

    /// A positive decimal number that fits a process id, with digits only.
    private static func processID(_ text: String) -> Int32? {
        guard !text.isEmpty, text.utf8.allSatisfy({ $0 >= UInt8(ascii: "0") && $0 <= UInt8(ascii: "9") }) else {
            return nil
        }
        return Int32(text)
    }

    /// An argument as it is echoed in a message: cut short and escaped, since it may hold anything.
    private static func quoted(_ argument: String) -> String {
        let shown = Shown(argument, limit: 40)
        return "\"" + Escaping.plain(shown.text) + (shown.isCut ? "..." : "") + "\""
    }
}
