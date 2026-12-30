// SPDX-License-Identifier: Apache-2.0

/// What `traffic-lab` is asked for.
public enum LabCommand: Sendable, Equatable {
    /// Both checks, one after the other: seven minutes.
    case check
    /// The soak, for so many minutes.
    case soak(minutes: Int)
    /// To be a stand-in: how the lab starts its own copies.
    case standIn

    static let usage = """
    Usage:
      traffic-lab check                  holds what the sampler reports against connections made for it: seven minutes
      traffic-lab soak [--minutes N]     the same under 50 process starts a second, for an hour or N minutes
    It connects to 127.0.0.1 alone, and looks at no process but its own. Scripts/traffic-lab/README.md says more.
    """

    /// Reads the arguments, without the program's own name; `nil` when they ask for nothing it does.
    init?(_ arguments: [String]) {
        switch arguments.count {
        case 1 where arguments[0] == "check": self = .check
        case 1 where arguments[0] == "soak": self = .soak(minutes: 60)
        case 1 where arguments[0] == StandIn.argument: self = .standIn
        case 3 where arguments[0] == "soak" && arguments[1] == "--minutes":
            guard let minutes = Int(arguments[2]), 1 ... 1440 ~= minutes else { return nil }
            self = .soak(minutes: minutes)
        default: return nil
        }
    }

    /// Runs what was asked for and gives the exit status: 0 when everything holds and was judged, 1 when something does
    /// not hold, 2 when it was not asked properly, 3 when the lab itself could not run, and 4 when a check held but for
    /// the shares, which it did not judge (`LabCheck.sharesNotJudged`). `program` is the path of the lab's program.
    public static func run(arguments: [String], program: String, say: (String) -> Void) async -> Int32 {
        guard let command = LabCommand(arguments) else {
            say(usage)
            return 2
        }
        do {
            switch command {
            case .standIn:
                guard var standIn = StandIn(program: program) else { return 2 }
                standIn.run()
                return 0
            case .check:
                return try await check(program: program, say: say)
            case let .soak(minutes):
                return try await soak(minutes: minutes, program: program, say: say)
            }
        } catch {
            let told = LabFailure.told(error)
            told.lines.forEach(say)
            return told.status
        }
    }

    private static func check(program: String, say: (String) -> Void) async throws -> Int32 {
        var outcomes: [LabCheck.Outcome] = []
        for check in LabCheck.all {
            let outcome = try await check.run(program: program)
            check.lines(outcome).forEach(say)
            outcomes.append(outcome)
        }
        let conclusion = LabCheck.conclusion(of: outcomes)
        say("")
        say(conclusion.line)
        return conclusion.status
    }

    private static func soak(minutes: Int, program: String, say: (String) -> Void) async throws -> Int32 {
        let load = LabReport.load
        let outcome = try await LabSoak(minutes: minutes).run(program: program, say: say)
        say(LabReport.line(loads: [load, LabReport.load]))
        (LabReport.lines(outcome.findings) + [""] + LabReport.verdict(outcome.broken)).forEach(say)
        return outcome.broken.isEmpty ? 0 : 1
    }
}
