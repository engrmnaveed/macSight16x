// SPDX-License-Identifier: Apache-2.0

import Darwin

/// The lab left running: shells without end, a set number of process starts a second, while the chain looks every
/// second. What it stored is compared a minute at a time, and nothing of a minute is kept after that, so the memory of
/// the lab says whether the chain's stays level.
struct LabSoak: Sendable {
    var minutes = 60

    /// How many processes the stand-ins start each second, the shells and their `curl`s together.
    var startsPerSecond = 50

    /// How long after its end a connection is compared: by then the look that misses it has come, and the pipeline has
    /// written it.
    static let margin = Duration.seconds(60)

    /// What one minute came to.
    struct Minute: Sendable {
        let allocated: UInt64
        let share: Double
    }

    /// What a soak came to.
    struct Outcome: Sendable {
        let findings: Findings
        let broken: [String]
    }

    /// Runs it. `say` is given each minute's row as it ends.
    func run(program: String, say: (String) -> Void) async throws -> Outcome {
        let run = try await LabRun.start(program: program, interval: .seconds(1))
        do {
            let outcome = try await carryOut(run, say)
            await run.end()
            return outcome
        } catch {
            await run.end()
            throw error
        }
    }

    private func carryOut(_ run: LabRun, _ say: (String) -> Void) async throws -> Outcome {
        let begin = run.clock.now + .seconds(1)
        var next = 1
        // The child that goes on after its agent has its orders beforehand, for the first minutes: nobody can pass it
        // one later.
        let outlived = Self.ordersOfTheOutlived(upTo: min(minutes, 9), next: &next)
        run.order(outlived, from: begin)
        run.stage.quitAgent()
        say("| Minute | Starts | Allocated | Footprint | Share of a core | Load | Looks | Gaps | Made | Seen | Wrong "
            + "| Under none | Broken |")
        say("|" + String(repeating: "---|", count: 13))
        var rows: [Minute] = []
        var used = Self.processorTime()
        for minute in 1 ... max(1, minutes) {
            for second in 0 ..< 60 {
                let due = Duration.seconds((minute - 1) * 60 + second)
                try await run.clock.sleep(until: begin + due - .milliseconds(500))
                run.order(orders(ofSecond: (minute - 1) * 60 + second, next: &next), from: begin)
            }
            await run.settle(before: run.clock.now - Self.margin)
            let now = Self.processorTime()
            let row = Minute(allocated: Self.allocated(), share: (now - used) / 60)
            used = now
            rows.append(row)
            say(Self.line(minute, row, starts: startsPerSecond * 60, run.ledger.findings))
        }
        try await run.clock.sleep(until: run.clock.now + Self.margin)
        await run.settle(before: run.clock.now - .seconds(30))
        let evictions = await run.chain.sessions.snapshot().counts.memoryEvictions
        var broken = LabRules(holdsShares: false).broken(run.ledger.findings) + Self.growth(rows.map(\.allocated))
        if evictions > 0 {
            broken.append("\(evictions) processes let go for want of room in the memory of sessions")
        }
        if run.server.answered < next - 1 {
            broken.append("\(next - 1 - run.server.answered) planned and never made, which is the lab's own fault")
        }
        await say(LabReport.line(run.chain.provider.forkWatchCounts))
        return Outcome(findings: run.ledger.findings, broken: broken)
    }

    // MARK: - What is made

    /// Whose shells start in turn: more of the two sessions of one agent, and all others among them.
    private static let turns: [LabOwner] = [
        .first, .beside, .program, .first, .beside, .inside, .first, .program, .beside, .deep,
    ]

    /// The orders of one second: a shell with one `curl` is two starts. One lasting connection comes with them, and
    /// every ten seconds one of the browser's.
    func orders(ofSecond second: Int, next: inout Int) -> [PlannedOrder] {
        let shells = max(1, startsPerSecond / 2)
        var orders = (0 ..< shells).map { index in
            let place = second * shells + index
            return PlannedOrder(
                due: .seconds(second) + .seconds(1) * index / shells, owner: Self.turns[place % Self.turns.count],
                maker: .child(atOnce: 1), hold: [20, 100, 300][place % 3], first: next + index
            )
        }
        let lasting = LabOwner.lasting.filter { $0 != .outlived }
        orders.append(PlannedOrder(
            due: .seconds(second) + .milliseconds(37 * (second % 27)), owner: lasting[second % lasting.count],
            maker: .lasting, hold: [500, 1000, 2500][second % 3], first: next + shells
        ))
        next += shells + 1
        if second % 10 == 0 {
            orders.append(PlannedOrder(
                due: .seconds(second), owner: .browser, maker: .lasting, hold: 2500, first: next
            ))
            next += 1
        }
        return orders
    }

    static func ordersOfTheOutlived(upTo minutes: Int, next: inout Int) -> [PlannedOrder] {
        let first = next
        next += minutes * 12
        return (0 ..< minutes * 12).map { index in
            PlannedOrder(
                due: .seconds(5 * index), owner: .outlived, maker: .lasting, hold: 2500, first: first + index
            )
        }
    }

    // MARK: - What it costs

    /// Whether the bytes held go on growing: from the third minute on they stay within a tenth of that minute's, or
    /// within 4 MB if that is more, as in the sampler's own soak.
    static func growth(_ allocated: [UInt64]) -> [String] {
        guard allocated.count >= 3, let most = allocated[2...].max() else { return [] }
        let settled = allocated[2]
        guard most > settled + max(settled / 10, 4 * 1_048_576) else { return [] }
        return ["the bytes held grew from \(megabytes(settled)) in the third minute to \(megabytes(most))"]
    }

    private static func line(_ minute: Int, _ row: Minute, starts: Int, _ found: Findings) -> String {
        let broken = LabRules(holdsShares: false).broken(found).count
        let parts = [
            "\(minute)", "\(starts)", megabytes(row.allocated), megabytes(footprint()),
            LabReport.percent(row.share * 100), LabReport.text(load: LabReport.load), "\(found.looks)", "\(found.gaps)",
            "\(found.made)",
            "\(found.seen)", "\(found.wrongInAll)", "\(found.underNoneInAll)", "\(broken)",
        ]
        return "| " + parts.joined(separator: " | ") + " |"
    }

    private static func megabytes(_ bytes: UInt64) -> String {
        "\((Double(bytes) / 104_857.6).rounded() / 10) MB"
    }

    /// The bytes that this process's allocations hold, in every zone.
    private static func allocated() -> UInt64 {
        var statistics = malloc_statistics_t()
        malloc_zone_statistics(nil, &statistics)
        return UInt64(statistics.size_in_use)
    }

    /// This process's memory as the system counts it.
    private static func footprint() -> UInt64 {
        var info = rusage_info_v4()
        // The call writes one `rusage_info_v4` into `info`.
        let read = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
            }
        }
        return read == 0 ? info.ri_phys_footprint : 0
    }

    /// The seconds of processor time this process used: the chain, the server and the comparing, not the stand-ins.
    private static func processorTime() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return [usage.ru_utime, usage.ru_stime].reduce(0) { $0 + Double($1.tv_sec) + Double($1.tv_usec) / 1e6 }
    }
}
