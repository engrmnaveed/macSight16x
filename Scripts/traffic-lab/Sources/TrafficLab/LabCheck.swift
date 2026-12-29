// SPDX-License-Identifier: Apache-2.0

import SightSampling

/// One check at one rate of looks: a plan is made, carried out and compared.
struct LabCheck: Sendable {
    /// The time between two looks: one second while a page of connections is open, five while none is.
    var interval: Duration

    var length: Duration
    var size: LabPlan.Size

    /// Whether the lab then keeps the sampler from looking twice, to see that both spans are told of.
    var hasDrill: Bool

    var rules: LabRules

    /// What `traffic-lab check` runs, one after the other. In both, the watched sessions start about two shells in
    /// three
    /// seconds, and a burst every twenty. That is a choice, and the floors hold for it alone: the fork watch spends no
    /// more than its budget of reads (docs/engineering/architecture.md §16.9), and more shells than that spend it. The
    /// README has what is then seen.
    static let all = [
        LabCheck(
            interval: .seconds(1),
            length: .seconds(150),
            size: LabPlan.Size(
                lives: [100, 250, 500, 1000, 2000, 3000], perLife: 60, childHolds: [20, 100, 300], perChildHold: 30,
                bursts: [8, 32, 8, 8, 32, 8, 8]
            ),
            hasDrill: true,
            rules: LabRules(holdsShares: true)
        ),
        LabCheck(
            interval: .seconds(5),
            length: .seconds(150),
            size: LabPlan.Size(
                lives: [500, 1000, 2000, 3000, 5000, 7000], perLife: 60, childHolds: [20, 100, 300], perChildHold: 30,
                bursts: [8, 32, 8, 8, 32, 8, 8]
            ),
            hasDrill: false,
            rules: LabRules(holdsShares: true)
        ),
    ]

    /// What a check came to.
    struct Outcome: Sendable {
        let findings: Findings
        let broken: [String]
        /// How long it took from each agent's start until Sight knew of its session, in the order they started.
        let untilKnown: [Duration]
        /// The processes that the memory of sessions let go to make room, which it should never have to.
        let memoryEvictions: Int
        let forkWatch: ForkWatchCounts
    }

    /// Carries it out. `program` is the lab's own program, which the stand-ins are copies of.
    func run(program: String) async throws -> Outcome {
        let run = try await LabRun.start(program: program, interval: interval)
        do {
            let outcome = try await carryOut(run)
            await run.end()
            return outcome
        } catch {
            await run.end()
            throw error
        }
    }

    private func carryOut(_ run: LabRun) async throws -> Outcome {
        let plan = LabPlan(interval: interval, length: length, size: size)
        let begin = run.clock.now + .seconds(1)
        let orders = plan.orders + (hasDrill ? Self.drill(after: plan) : [])
        run.order(orders, from: begin)
        run.stage.quitAgent()
        if hasDrill {
            try await Self.keepFromLooking(run, from: begin + length)
        }
        let planned = orders.flatMap(\.connections).count
        try await run.clock.sleep(until: begin + (orders.map(\.due).max() ?? .zero))
        // One that was not made is counted and no reason to wait for ever.
        try? await run.wait("the last answer", atMost: .seconds(40)) { run.server.answered >= planned }
        try await run.waitForLooks(3)
        // The pipeline writes every fifteen seconds. What has no end by then is found below.
        try? await run.wait("the last write", atMost: .seconds(40)) { await run.chain.sink.open == 0 }
        let evictions = await run.chain.sessions.snapshot().counts.memoryEvictions
        // It hands over what it still holds as it stops.
        await run.chain.pipeline.stop(rebuilding: false)
        await run.settle(before: .seconds(1_000_000))
        let findings = run.ledger.findings
        var broken = rules.broken(findings)
        if run.server.answered < planned {
            broken.append("\(planned - run.server.answered) planned and never made, which is the lab's own fault")
        }
        if findings.browserSeen == 0 {
            broken.append("none of the browser's was reported, so nothing is shown of what is kept of them")
        }
        return await Outcome(
            findings: findings, broken: broken, untilKnown: run.untilKnown, memoryEvictions: evictions,
            forkWatch: run.chain.provider.forkWatchCounts
        )
    }

    /// What is made while no look comes: two connections that no look can see, one of them so long that a look would
    /// always see it, and then one more.
    static func drill(after plan: LabPlan) -> [PlannedOrder] {
        let next = (plan.orders.map { $0.first + $0.connections.count }.max() ?? 1)
        return [(2.2, LabOwner.first, 1000), (2.2, .beside, 2500), (9.7, .first, 1000)].enumerated()
            .map { index, one in
                PlannedOrder(
                    due: plan.length + .seconds(one.0), owner: one.1, maker: .drill, hold: one.2, first: next + index
                )
            }
    }

    /// Holds one look up for four seconds, then turns the sampler off for three.
    private static func keepFromLooking(_ run: LabRun, from begin: Duration) async throws {
        try await run.clock.sleep(until: begin + .seconds(1))
        run.chain.reads.holdNextLook(for: .seconds(4))
        try await run.clock.sleep(until: begin + .seconds(9))
        await run.chain.provider.switchOff()
        try await run.clock.sleep(until: begin + .seconds(12))
        await run.chain.provider.switchOn()
    }

    /// What it found, in words.
    func lines(_ outcome: Outcome) -> [String] {
        [
            "",
            "## A look every \(Int(interval / .seconds(1))) s",
            "",
            "From an agent's start until its session was known, in the order they started: "
                + outcome.untilKnown.map(LabReport.seconds).joined(separator: ", ") + ".",
            "Processes let go for want of room in the memory of sessions: \(outcome.memoryEvictions).",
            LabReport.line(outcome.forkWatch),
        ] + LabReport.lines(outcome.findings) + [""] + LabReport.verdict(outcome.broken)
    }
}
