// SPDX-License-Identifier: Apache-2.0

import SightSampling

/// Whether the fork watch stays within its budget while an agent works: a shell of its session runs short commands at a
/// steady pace, and the provider's status says whether the watch was at its limit meanwhile.
///
/// At the ordinary pace it must never be. At one that costs more than the budget gains it has to be, or "never" would
/// say nothing: the sign could be broken.
struct LabPace: Sendable {
    /// How many commands are run each second.
    enum Rate: Int, Sendable {
        /// An agent's ordinary work.
        case ordinary = 2
        /// More than the budget pays for.
        case overTheBudget = 8

        /// How many shells run them, in turn. Each runs one command at a time and two a second, so at the higher rate
        /// it takes four.
        var shells: Int {
            rawValue / Rate.ordinary.rawValue
        }
    }

    /// How long the server holds each command's connection, in milliseconds. The command takes a little longer.
    static let hold = 180

    /// How long each part of the measurement takes, in seconds, and the load it has to be under. A shorter run, or one
    /// on a busier Mac, is a trial.
    static let wholeLength = 600
    static let quietLoad = 4.0

    /// The most that a command may cost, in the budget's reads.
    static let mostPerCommand = 400.0

    var rate = Rate.ordinary

    /// The time between two looks.
    var interval: Duration

    /// How long the shells work.
    var seconds = Self.wholeLength

    /// How many commands there are.
    var commands: Int {
        rate.rawValue * seconds
    }

    /// How many of their connections have to be seen: 99 in 100, rounded up.
    var fewestSeen: Int {
        (commands * 99 + 99) / 100
    }

    /// What `traffic-lab pace` runs, one after the other: with a look every second, as while a page of connections is
    /// open, and with one every five.
    static func both(_ rate: Rate, seconds: Int) -> [LabPace] {
        [1, 5].map { LabPace(rate: rate, interval: .seconds($0), seconds: seconds) }
    }

    /// What a run came to.
    struct Outcome: Sendable {
        let figures: PaceFigures
        /// The load at the start and at the end.
        let loads: [Double?]
        /// The budget the watch ran with.
        let budget: WatchBudget
        /// A timeout still counts if the missing answer came in the meantime.
        var timeouts: [String] = []
    }

    // MARK: - The run

    /// The commands, in their order.
    ///
    /// Each comes a little sooner after the one before than the rate asks, by so much that together they gain the time
    /// between two. So they begin at every moment between two looks and between two polls, as an agent's do. At exactly
    /// two a second each would begin at the same moment after a look as the one before the last, and a run would show
    /// that one moment, a good one or a bad one, and no other.
    var orders: [PlannedOrder] {
        let step = Duration.seconds(1) / rate.rawValue
        return (0 ..< commands).map { index in
            PlannedOrder(
                due: step * index - step * index / commands, owner: .first, maker: .command, hold: Self.hold,
                first: index + 1
            )
        }
    }

    /// Carries it out. `program` is the lab's own program, which the stand-in is a copy of.
    func run(program: String) async throws -> Outcome {
        let loadAtTheStart = LabReport.load
        let run = try await LabRun.start(program: program, interval: interval, cast: .oneAgent(shells: rate.shells))
        do {
            let outcome = try await carryOut(run, loadAtTheStart: loadAtTheStart)
            await run.end()
            return outcome
        } catch {
            await run.end()
            throw error
        }
    }

    private func carryOut(_ run: LabRun, loadAtTheStart: Double?) async throws -> Outcome {
        let provider = run.chain.provider
        // The agent and its shells. What it took to find them is no part of what the commands cost.
        let isWatched = try await run.wait(atMost: LabRun.hangs) {
            await provider.status.processesWatched > rate.shells
        }
        guard isWatched else { throw LabFailure.sightDidNot("come to watch the agent's shells") }
        let begin = run.clock.now + .seconds(1)
        let end = begin + .seconds(seconds)
        run.ledger.commandDeadline = end
        // Queue the first batch ahead of time, then take the baseline when the work starts.
        var left = orders[...]
        func sendNextBatch() async throws {
            guard let next = left.first else { return }
            try await run.clock.sleep(until: begin + next.due - .milliseconds(500))
            let coming = left.prefix { $0.due < next.due + .seconds(1) }
            run.order(Array(coming), from: begin)
            left = left.dropFirst(coming.count)
        }
        try await sendNextBatch()
        try await run.clock.sleep(until: begin)
        let before = await WatchReading(provider.status)
        while !left.isEmpty {
            try await sendNextBatch()
        }
        try await run.clock.sleep(until: end)
        let workEnd = await WatchReading(provider.status)
        let timeouts = try await run.waitForTheLast(of: commands)
        let loads = [loadAtTheStart, LabReport.load]
        let after = await WatchReading(provider.status)
        let budget = await provider.forkWatchState.budget
        await run.settleAll()
        let findings = run.ledger.findings
        return Outcome(
            figures: PaceFigures(
                from: before, workEnd: workEnd, to: after, perRound: budget.perRound, made: findings.made,
                seen: findings.seen
            ),
            loads: loads,
            budget: budget,
            timeouts: timeouts
        )
    }

    // MARK: - The verdict

    /// One figure beside its bound.
    struct Row: Sendable, Equatable {
        let what: String
        let found: String
        let bound: String
        let holds: Bool
    }

    /// Every figure beside its bound. Over the budget only the sign is judged: the rest is what being over it does.
    func rows(_ found: PaceFigures) -> [Row] {
        let isOrdinary = rate == .ordinary
        func row(_ what: String, _ found: String, _ bound: String, _ holds: Bool) -> Row {
            Row(what: what, found: found, bound: isOrdinary ? bound : "not judged", holds: holds || !isOrdinary)
        }
        func none(_ what: String, _ count: UInt64) -> Row {
            row(what, "\(count)", "0", count == 0)
        }
        let limited = found.limited.map { "from \(LabReport.seconds($0.from)) to \(LabReport.seconds($0.to))" }
        return [
            Row(
                what: "The watch at its limit", found: limited ?? "never", bound: isOrdinary ? "never" : "has to come",
                holds: (limited == nil) == isOrdinary
            ),
            none("Polls put off", found.pollsPutOff),
            none("Times that notices were held back", found.noticesHeldBack),
            none("New programs left to the looks", found.childrenLeftToLooks),
            row(
                "Connections seen", "\(found.seen) of \(commands), \(found.made) of them made",
                "at least \(fewestSeen)", found.seen >= fewestSeen
            ),
            row(
                "Reads a command", cost(of: found),
                "at most \(LabReport.tenths(Self.mostPerCommand))",
                found.spentPerCommand.map { $0 <= Self.mostPerCommand } ?? false
            ),
        ]
    }

    /// Rounding a small overrun to the bound would make a failure look like a pass.
    private func cost(of found: PaceFigures) -> String {
        guard let cost = found.spentPerCommand else { return "not known" }
        let text = LabReport.tenths(cost)
        if cost > Self.mostPerCommand, text == LabReport.tenths(Self.mostPerCommand) {
            return "\(found.spent) / \(found.made)"
        }
        return text
    }

    /// Both rates need the whole workload and fresh reads before there is anything to judge.
    func missing(_ outcome: Outcome) -> [String] {
        var missing = outcome.timeouts
        let found = outcome.figures
        if found.made != commands {
            missing.append("Only \(found.made) of \(commands) commands got an answer after the full hold.")
        }
        if !found.readDuringWork {
            missing.append("The watch showed no new round with reads during the work.")
        }
        return missing
    }

    /// The figures that are outside their bounds, in words. Empty when all hold.
    func broken(_ found: PaceFigures) -> [String] {
        rows(found).filter { !$0.holds }.map { "\($0.what): \($0.found). The bound: \($0.bound)." }
    }

    /// Whether a run is the measurement and no trial.
    func isMeasurement(loads: [Double?]) -> Bool {
        seconds >= Self.wholeLength && loads.count == 2 && loads.allSatisfy { ($0 ?? .infinity) < Self.quietLoad }
    }

    /// What it found, in words.
    func lines(_ outcome: Outcome) -> [String] {
        let budget = outcome.budget
        let missing = missing(outcome)
        let verdict = missing.isEmpty ? LabReport.verdict(broken(outcome.figures)) : ["NO VERDICT."] + missing
        return [
            "",
            "## \(rate.rawValue) commands a second for \(seconds) s, a look every \(Int(interval / .seconds(1))) s",
            "",
            LabReport.line(loads: outcome.loads),
            "The watch spent \(outcome.figures.spent / UInt64(max(1, seconds))) reads a second, a round counted as "
                + "\(budget.perRound). The budget gains \(budget.perSecond) a second and holds up to \(budget.burst).",
            "",
            "| What | Found | Bound |",
            "|---|---|---|",
        ] + rows(outcome.figures).map { "| \($0.what) | \($0.found) | \($0.bound) |" } + [""]
            + verdict
    }

    /// What the parts came to together: the last line there is to say, and the exit status.
    static func conclusion(of parts: [(pace: LabPace, outcome: Outcome)]) -> (line: String, status: Int32) {
        let trial = parts.contains { !$0.pace.isMeasurement(loads: $0.outcome.loads) }
        let suffix = trial ? trialNote : ""
        guard parts.map(\.pace.interval) == [.seconds(1), .seconds(5)],
              parts.allSatisfy({ $0.pace.missing($0.outcome).isEmpty })
        else {
            return ("NO VERDICT. The work or the readings were incomplete." + suffix, 3)
        }
        guard parts.allSatisfy({ $0.pace.broken($0.outcome.figures).isEmpty }) else {
            return ("Does not hold in all. See the figures above." + suffix, 1)
        }
        return ("Holds in all." + suffix, 0)
    }

    static let trialNote = " TRIAL. The measurement takes at least \(wholeLength) s per part and a load under "
        + "\(LabReport.text(load: quietLoad)) at the start and end of each."
}
