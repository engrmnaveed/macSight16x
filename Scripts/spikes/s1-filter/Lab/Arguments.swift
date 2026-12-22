// SPDX-License-Identifier: Apache-2.0

/// What the lab was asked to do. Every number is held to a fixed range, so no subcommand runs without an end.
enum LabCommand: Equatable, Sendable {
    case names
    case loopback
    case burst(remote: Bool, seconds: Int)
    case hold(remote: Bool, seconds: Int)
    case roundTrips
    case spawn(count: Int)
    /// What each child of `spawn` runs: one connection, then the end. It prints nothing.
    case spawnChild
    case networkQuality(runs: Int)
    /// The app's path, as given on the command line; only ever handed to the file system.
    case xpcProbe(app: String)
}

/// The command line, read strictly: an argument the lab does not know, a number out of range, or anything left over
/// is a usage error, and the lab runs nothing. No argument is ever printed back.
enum Arguments {
    static let spawnChild = "spawn-child"
    static let usage = """
    usage: s1-lab names
           s1-lab loopback
           s1-lab burst [--remote] [--seconds 1-300]
           s1-lab hold [--remote] [--seconds 5-300]
           s1-lab rr
           s1-lab spawn [--count 1-500]
           s1-lab nq [--runs 1-10]
           s1-lab xpc-probe --app <path to the installed app>
    Each prints one report as JSON: numbers and fixed names only.
    """
    /// The subcommands that take no option.
    private static let plain: [String: LabCommand] = [
        "names": .names, "loopback": .loopback, "rr": .roundTrips, spawnChild: .spawnChild,
    ]
    /// The longest path accepted for `--app`.
    static let pathLimit = 1024

    static func parse(_ arguments: [String]) -> LabCommand? {
        guard let first = arguments.first else {
            return nil
        }
        let options = Array(arguments.dropFirst())
        if let command = plain[first] {
            return options.isEmpty ? command : nil
        }
        switch first {
        case "burst":
            return timed(options, range: 1 ... Burst.maximumSeconds, otherwise: Burst.defaultSeconds)
                .map { .burst(remote: $0.remote, seconds: $0.seconds) }
        case "hold":
            return timed(options, range: Hold.minimumSeconds ... Hold.maximumSeconds, otherwise: Hold.defaultSeconds)
                .map { .hold(remote: $0.remote, seconds: $0.seconds) }
        case "spawn":
            return number(options, flag: "--count", range: 1 ... Spawn.maximumCount, otherwise: Spawn.defaultCount)
                .map { .spawn(count: $0) }
        case "nq":
            return number(
                options,
                flag: "--runs",
                range: 1 ... NetworkQuality.maximumRuns,
                otherwise: NetworkQuality.defaultRuns
            )
            .map { .networkQuality(runs: $0) }
        case "xpc-probe": return xpcProbe(options)
        default: return nil
        }
    }

    private static func xpcProbe(_ options: [String]) -> LabCommand? {
        guard options.count == 2, options[0] == "--app", !options[1].isEmpty, options[1].utf8.count <= pathLimit else {
            return nil
        }
        return .xpcProbe(app: options[1])
    }

    /// The options `burst` and `hold` share, in either order and each at most once: `--remote`, and `--seconds` with a
    /// whole number in range.
    private static func timed(
        _ options: [String], range: ClosedRange<Int>, otherwise: Int
    ) -> (remote: Bool, seconds: Int)? {
        var remote = false
        var seconds: Int?
        var index = 0
        while index < options.count {
            switch options[index] {
            case "--remote" where !remote:
                remote = true
                index += 1
            case "--seconds" where seconds == nil && index + 1 < options.count:
                guard let value = whole(options[index + 1], in: range) else {
                    return nil
                }
                seconds = value
                index += 2
            default:
                return nil
            }
        }
        return (remote, seconds ?? otherwise)
    }

    /// No options (the default), or exactly `flag` and a whole number in range.
    private static func number(_ options: [String], flag: String, range: ClosedRange<Int>, otherwise: Int) -> Int? {
        if options.isEmpty {
            return otherwise
        }
        guard options.count == 2, options[0] == flag else {
            return nil
        }
        return whole(options[1], in: range)
    }

    /// A whole number of at most four digits, in range; nil for anything else.
    static func whole(_ text: String, in range: ClosedRange<Int>) -> Int? {
        let digits = Array(text.utf8)
        guard !digits.isEmpty, digits.count <= 4,
              digits.allSatisfy({ $0 >= UInt8(ascii: "0") && $0 <= UInt8(ascii: "9") }),
              let value = Int(text), range.contains(value)
        else {
            return nil
        }
        return value
    }
}
