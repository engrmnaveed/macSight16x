// SPDX-License-Identifier: Apache-2.0

@testable import SightVitals
import Testing

struct PowerSourcesReadTests {
    @Test func `one read is one attempt, and a failure is reported at once`() async {
        let script = ScriptedPowerSources(nil, BatteryFixtures.snapshot([]))
        #expect(await script.read.once() == nil)
        #expect(script.reads == 1)
    }

    @Test func `reading until answered stops at the first answer`() async {
        let script = ScriptedPowerSources(nil, BatteryFixtures.snapshot([]))
        #expect(await script.read.untilAnswered() == .answered(BatteryFixtures.snapshot([])))
        #expect(script.reads == 2)
    }

    @Test func `reading until answered gives up after a few attempts`() async {
        let script = ScriptedPowerSources(nil)
        #expect(await script.read.untilAnswered() == .unanswered)
        #expect(script.reads == PowerSourcesRead.attempts)
    }

    @Test func `a request cancelled before it could read does not read, and concludes nothing`() async {
        let script = ScriptedPowerSources(BatteryFixtures.snapshot([]))
        let read = script.read
        #expect(await inCancelledTask { await read.untilAnswered() } == .interrupted)
        #expect(await inCancelledTask { await read.attempt() } == .notRead)
        #expect(await inCancelledTask { await read.once() } == nil)
        #expect(script.reads == 0)
    }

    @Test(.timeLimit(.minutes(10)))
    func `a request cancelled after a failed read stops trying and concludes nothing`() async {
        let script = ScriptedPowerSources(nil)
        let read = script.read(pause: .seconds(3600))
        let request = Task { await read.untilAnswered() }
        while script.reads == 0 {
            await Task.yield()
        }
        request.cancel()
        #expect(await request.value == .interrupted)
        #expect(script.reads == 1)
    }

    @Test(.timeLimit(.minutes(10)))
    func `behind a stuck read a request concludes nothing, and never that the interface is missing`() async {
        let stuck = StuckRead()
        let reads = RunCount()
        let read = PowerSourcesRead(read: {
            reads.add()
            stuck.block()
            return nil
        }, pause: .zero, reader: OffPoolReader(label: "test", patience: .seconds(3600)))
        let held = Task { await read.attempt() }
        await stuck.untilStarted()

        // A caller in line when the read becomes overdue is let go; one that comes after is refused at once.
        let waiting = Task { await read.untilAnswered() }
        while !Task.isCancelled, read.reader.waitingCallers == 0 {
            await Task.yield()
        }
        read.reader.expireCurrentRead()
        #expect(await waiting.value == .interrupted)
        #expect(await read.untilAnswered() == .interrupted)
        #expect(await read.attempt() == .notRead)
        #expect(await read.once() == nil)

        stuck.release()
        #expect(await held.value == .noInformation)
        #expect(reads.value == 1)
    }

    /// A read whose first call blocks until `stuck` is released, and whose calls return `results` in order.
    static func held(_ stuck: StuckRead, _ runs: RunCount, results: [PowerSourcesSnapshot?]) -> PowerSourcesRead {
        PowerSourcesRead(read: {
            runs.add()
            let run = runs.value
            if run == 1 {
                stuck.block()
            }
            return results[run - 1]
        }, pause: .zero, reader: OffPoolReader(label: "test", patience: .seconds(3600)))
    }

    /// Starts an attempt, and returns once it is in line with `ahead` callers already waiting.
    static func startWaiting(
        _ read: PowerSourcesRead,
        behind ahead: Int
    ) async -> Task<PowerSourcesRead.Attempt, Never> {
        let task = Task { await read.attempt() }
        while !Task.isCancelled, read.reader.waitingCallers == ahead {
            await Task.yield()
        }
        return task
    }

    @Test(.timeLimit(.minutes(10)), arguments: [BatteryFixtures.snapshot([BatteryFixtures.charging]), nil])
    func `callers that ask at the same moment share one read, whatever it returned`(
        shared: PowerSourcesSnapshot?
    ) async {
        let stuck = StuckRead()
        let runs = RunCount()
        let first = BatteryFixtures.snapshot([])
        let read = Self.held(stuck, runs, results: [first, shared, BatteryFixtures.snapshot([BatteryFixtures.full])])
        let held = Task { await read.attempt() }
        await stuck.untilStarted()

        // Both ask while the first read is running: neither may have its result, which is older than their request.
        // The first of them reads; the second finds that read newer than its request, and makes no call.
        let one = await Self.startWaiting(read, behind: 0)
        let other = await Self.startWaiting(read, behind: 1)
        stuck.release()

        let expected = shared.map(PowerSourcesRead.Attempt.answered) ?? .noInformation
        #expect(await held.value == .answered(first))
        #expect(await one.value == expected)
        #expect(await other.value == expected)
        #expect(runs.value == 2)

        // A caller that asks afterwards reads for itself.
        #expect(await read.attempt() == .answered(BatteryFixtures.snapshot([BatteryFixtures.full])))
        #expect(runs.value == 3)
    }

    @Test func `sources made with one value share its reader, and each value has its own`() {
        let script = ScriptedPowerSources(nil)
        let read = script.read
        let copy = read
        #expect(read.reader === copy.reader)
        #expect(read.reader !== script.read.reader)
        #expect(PowerSourcesRead.live.reader === PowerSourcesRead.live.reader)
    }

    @Test func `the rule is slower than the standard one`() {
        #expect(PowerSourcesRead.rule.whileWatched == .seconds(5))
        #expect(PowerSourcesRead.rule.otherwise == .seconds(60))
    }
}
