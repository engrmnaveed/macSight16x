// SPDX-License-Identifier: Apache-2.0

/// What the lab was asked to do.
enum LabInvocation: Equatable, Sendable {
    /// Makes one of the two sets of traffic and writes the truth to a new file at `truth`.
    case run(LabCommandName, truth: String)
    /// What a short child runs: one connection to the lab's server on 127.0.0.1, then the end.
    case child(port: UInt16)
}

/// The command line, read strictly: anything unknown, missing or left over is a usage error, and the lab does nothing.
/// No argument is ever printed back.
enum LabArguments {
    static let child = "child"
    /// The longest path taken.
    static let pathLimit = 1024
    static let usage = """
    usage: s3-lab known --truth <new file>
           s3-lab load --truth <new file>
    Makes known traffic, writes which of its processes used which ports to the new file, and prints a report as JSON:
    numbers and fixed names only. Run it as an ordinary user, never with sudo.
    """

    static func parse(_ arguments: [String]) -> LabInvocation? {
        guard let first = arguments.first else {
            return nil
        }
        if first == child {
            return arguments.count == 2 ? port(arguments[1]).map { .child(port: $0) } : nil
        }
        guard let command = LabCommandName(rawValue: first), arguments.count == 3, arguments[1] == "--truth",
              !arguments[2].isEmpty, arguments[2].utf8.count <= pathLimit
        else {
            return nil
        }
        return .run(command, truth: arguments[2])
    }

    /// A port number in plain digits, 1 to 65535.
    private static func port(_ text: String) -> UInt16? {
        guard text.utf8.count <= 5, text.utf8.allSatisfy({ (UInt8(ascii: "0") ... UInt8(ascii: "9")).contains($0) }),
              let port = UInt16(text), port > 0
        else {
            return nil
        }
        return port
    }
}
