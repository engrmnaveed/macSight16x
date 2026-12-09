// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightVitals
import Testing

/// The schedule is pure, so these tests drive it by hand with exact times, in seconds since the sampler started.
struct SamplingScheduleTests {
    typealias Step = SamplingSchedule.Step

    static let cpu = MetricSourceID("cpu")
    static let power = MetricSourceID("power")

    // MARK: - Rates

    @Test func `nobody watching: a read at the start, then every five seconds`() {
        var schedule = Self.schedule(isWatched: false)
        #expect(Self.steps(&schedule, at: 0) == [.read(Self.cpu, slot: 0)])
        #expect(schedule.nextWake() == 5)
        #expect(Self.steps(&schedule, at: 4.9).isEmpty)
        #expect(Self.steps(&schedule, at: 5) == [.read(Self.cpu, slot: 5)])
        #expect(schedule.nextWake() == 10)
    }

    @Test func `watched: a read every second`() {
        var schedule = Self.schedule(isWatched: true)
        for second in 0 ... 4 {
            #expect(Self.steps(&schedule, at: Double(second)) == [.read(Self.cpu, slot: Int64(second))])
            #expect(schedule.nextWake() == Int64(second + 1))
        }
    }

    // MARK: - Switching rate

    @Test func `from five seconds to one: the next read is the next whole second`() {
        var schedule = Self.schedule(isWatched: false)
        _ = Self.steps(&schedule, at: 0)
        _ = Self.steps(&schedule, at: 10)
        schedule.setWatched([Self.cpu], at: .milliseconds(12300))
        #expect(schedule.nextWake() == 13)
        // Slots 11 and 12 belonged to the five-second rule, so they are not missed.
        #expect(Self.steps(&schedule, at: 13) == [.read(Self.cpu, slot: 13)])
        #expect(schedule.nextWake() == 14)
    }

    @Test func `from one second to five: the next read is the next five-second slot`() {
        var schedule = Self.schedule(isWatched: true)
        for second in 0 ... 12 {
            _ = Self.steps(&schedule, at: Double(second))
        }
        schedule.setWatched([], at: .milliseconds(12300))
        #expect(schedule.nextWake() == 15)
        #expect(Self.steps(&schedule, at: 15) == [.read(Self.cpu, slot: 15)])
    }

    @Test func `a switch on a slot that was already read does not read it again`() {
        var schedule = Self.schedule(isWatched: true)
        for second in 0 ... 10 {
            _ = Self.steps(&schedule, at: Double(second))
        }
        schedule.setWatched([], at: .seconds(10))
        #expect(schedule.nextWake() == 15)
        schedule.setWatched([Self.cpu], at: .seconds(10))
        #expect(schedule.nextWake() == 11)
        #expect(Self.steps(&schedule, at: 10).isEmpty)
    }

    @Test func `a switch on a slot not yet read reads it`() {
        var schedule = Self.schedule(isWatched: false)
        _ = Self.steps(&schedule, at: 0)
        _ = Self.steps(&schedule, at: 5)
        schedule.setWatched([Self.cpu], at: .seconds(7))
        #expect(Self.steps(&schedule, at: 7) == [.read(Self.cpu, slot: 7)])
    }

    @Test func `switching back and forth between two slots reads once`() {
        var schedule = Self.schedule(isWatched: false)
        _ = Self.steps(&schedule, at: 0)
        schedule.setWatched([Self.cpu], at: .milliseconds(2100))
        schedule.setWatched([], at: .milliseconds(2200))
        schedule.setWatched([Self.cpu], at: .milliseconds(2300))
        #expect(schedule.nextWake() == 3)
        #expect(Self.steps(&schedule, at: 3) == [.read(Self.cpu, slot: 3)])
    }

    /// Switches at random times, checked against what the rule promises: reads exactly one interval apart while the
    /// interval holds, and after a switch, the first slot of the new interval at or after it. Nothing read twice,
    /// nothing missed.
    @Test(arguments: 1 ... 20)
    func `random switches lose and repeat nothing`(seed: UInt64) {
        var random = SeededRandom(seed: seed)
        var switches: [(at: Duration, watched: Bool)] = []
        var time = Duration.zero
        for _ in 0 ..< 60 {
            time += .milliseconds(Int64(random.next(upTo: 9000)))
            switches.append((time, random.next(upTo: 2) == 0))
        }
        let end = time + .seconds(20)
        var schedule = Self.schedule(isWatched: false)
        let steps = Self.drive(&schedule, switches: switches, until: end)

        var reads: [Int64] = []
        for step in steps {
            guard case let .read(_, slot) = step else {
                Issue.record("Expected only reads, got \(step)")
                continue
            }
            reads.append(slot)
        }
        #expect(reads.first == 0)
        for (earlier, later) in zip(reads, reads.dropFirst()) {
            #expect(later > earlier, "slot \(later) read again or out of order")
            let interval: Int64 = Self.isWatched(at: .seconds(later), switches) ? 1 : 5
            #expect(later % interval == 0, "slot \(later) is off the grid of its interval")
            let lastSwitch = switches.last { $0.at > .seconds(earlier) && $0.at <= .seconds(later) }?.at
            if let lastSwitch {
                // The first slot of the new interval at or after the switch.
                #expect(.seconds(later) >= lastSwitch)
                #expect(.seconds(later) - lastSwitch < .seconds(interval), "slot \(later) came late after a switch")
            } else {
                #expect(later - earlier == interval, "a slot was lost between \(earlier) and \(later)")
            }
        }
    }

    // MARK: - Slow reads, late wakeups, first reads

    @Test func `a slot that comes while the read is still running is missed: fell behind`() {
        var schedule = Self.schedule(isWatched: true)
        #expect(schedule.steps(at: .zero) == [.read(Self.cpu, slot: 0)])
        #expect(schedule.nextWake() == 1)
        #expect(schedule.steps(at: .seconds(1)) == [.missed(Self.cpu, from: 1, until: 2, reason: .fellBehind)])
        #expect(schedule.steps(at: .seconds(2)) == [.missed(Self.cpu, from: 2, until: 3, reason: .fellBehind)])
        schedule.finishedReading(Self.cpu, succeeded: true)
        #expect(schedule.nextWake() == 3)
        #expect(schedule.steps(at: .seconds(3)) == [.read(Self.cpu, slot: 3)])
    }

    @Test func `a slow source does not hold up another`() {
        var schedule = Self.schedule(isWatched: true)
        schedule.set(Self.power, rule: .standard, isActive: true, isWatched: true, at: .zero)
        #expect(schedule.steps(at: .zero) == [.read(Self.cpu, slot: 0), .read(Self.power, slot: 0)])
        schedule.finishedReading(Self.power, succeeded: true)
        #expect(schedule.steps(at: .seconds(1)) == [
            .missed(Self.cpu, from: 1, until: 2, reason: .fellBehind),
            .read(Self.power, slot: 1),
        ])
    }

    @Test func `waking late skips the slots that passed: not running`() {
        var schedule = Self.schedule(isWatched: true)
        _ = Self.steps(&schedule, at: 0)
        #expect(Self.steps(&schedule, at: 4.5) == [
            .missed(Self.cpu, from: 1, until: 4, reason: .notRunning),
            .read(Self.cpu, slot: 4),
        ])
        #expect(schedule.nextWake() == 5)
    }

    @Test func `missed slots end at the start of the slot after the last, at the interval in force`() {
        var schedule = Self.schedule(isWatched: false)
        #expect(schedule.interval(of: Self.cpu) == 5)
        #expect(schedule.steps(at: .zero) == [.read(Self.cpu, slot: 0)])
        // One slot while the read runs: one interval, five seconds.
        #expect(schedule.steps(at: .seconds(5)) == [.missed(Self.cpu, from: 5, until: 10, reason: .fellBehind)])
        schedule.finishedReading(Self.cpu, succeeded: true)
        // The slots at 10, 15 and 20 s pass before a wakeup at 27 s: three intervals. The slot at 25 s is read.
        #expect(Self.steps(&schedule, at: 27) == [
            .missed(Self.cpu, from: 10, until: 25, reason: .notRunning),
            .read(Self.cpu, slot: 25),
        ])

        // At one second, from 27 s on, a slot is one second long.
        schedule.setWatched([Self.cpu], at: .seconds(27))
        #expect(schedule.interval(of: Self.cpu) == 1)
        #expect(Self.steps(&schedule, at: 30.5) == [
            .missed(Self.cpu, from: 27, until: 30, reason: .notRunning),
            .read(Self.cpu, slot: 30),
        ])
        #expect(schedule.interval(of: Self.power) == nil)
    }

    @Test func `waking late within the slot misses nothing`() {
        var schedule = Self.schedule(isWatched: false)
        _ = Self.steps(&schedule, at: 0)
        #expect(Self.steps(&schedule, at: 5.8) == [.read(Self.cpu, slot: 5)])
    }

    @Test func `a late first read misses nothing, because nothing was read before it`() {
        var schedule = Self.schedule(isWatched: true)
        #expect(Self.steps(&schedule, at: 2.5) == [.read(Self.cpu, slot: 2)])
    }

    @Test func `a source added later starts at its next slot`() {
        var schedule = Self.schedule(isWatched: false)
        _ = Self.steps(&schedule, at: 0)
        schedule.set(Self.power, rule: .standard, isActive: true, isWatched: false, at: .milliseconds(12300))
        #expect(schedule.nextWake() == 5)
        _ = Self.steps(&schedule, at: 5)
        _ = Self.steps(&schedule, at: 10)
        #expect(schedule.nextWake() == 15)
        #expect(Self.steps(&schedule, at: 15) == [.read(Self.cpu, slot: 15), .read(Self.power, slot: 15)])
    }

    // MARK: - Rules of a source's own

    @Test func `a source not read while nobody looks has no slots and no gaps then`() {
        let rule = SamplingRule(whileWatched: .seconds(5), otherwise: nil)
        var schedule = Self.schedule(Self.power, rule: rule, isWatched: true)
        #expect(Self.steps(&schedule, at: 0) == [.read(Self.power, slot: 0)])
        #expect(schedule.nextWake() == 5)
        schedule.setWatched([], at: .seconds(3))
        #expect(schedule.nextWake() == nil)
        #expect(Self.steps(&schedule, at: 60).isEmpty)
        schedule.setWatched([Self.power], at: .milliseconds(62300))
        #expect(schedule.nextWake() == 65)
        #expect(Self.steps(&schedule, at: 65) == [.read(Self.power, slot: 65)])
    }

    @Test func `sources with different rules share wakeups`() {
        var schedule = Self.schedule(isWatched: true)
        let rule = SamplingRule(whileWatched: .seconds(5), otherwise: .seconds(15))
        schedule.set(Self.power, rule: rule, isActive: true, isWatched: true, at: .zero)
        var wakes: [Int64] = []
        var now = 0.0
        while now <= 10 {
            _ = Self.steps(&schedule, at: now)
            guard let next = schedule.nextWake() else { break }
            wakes.append(next)
            now = Double(next)
        }
        #expect(wakes == Array(1 ... 11))
    }

    @Test func `an inactive source is not read, and is not read twice when it comes back`() {
        var schedule = Self.schedule(isWatched: true)
        _ = Self.steps(&schedule, at: 0)
        _ = Self.steps(&schedule, at: 1)
        schedule.set(Self.cpu, rule: .standard, isActive: false, isWatched: true, at: .seconds(1))
        #expect(schedule.nextWake() == nil)
        // Back in the second it was last read: the next read is the next second.
        schedule.set(Self.cpu, rule: .standard, isActive: true, isWatched: true, at: .seconds(1))
        #expect(schedule.nextWake() == 2)
        schedule.set(Self.cpu, rule: .standard, isActive: false, isWatched: true, at: .milliseconds(1500))
        #expect(Self.steps(&schedule, at: 3).isEmpty)
        // Slots 2 and 3 passed while it was inactive: they are not missed.
        schedule.set(Self.cpu, rule: .standard, isActive: true, isWatched: true, at: .milliseconds(3500))
        #expect(schedule.nextWake() == 4)
        #expect(Self.steps(&schedule, at: 4) == [.read(Self.cpu, slot: 4)])
    }

    // MARK: - Helpers

    /// Runs the schedule as the sampler does, with reads that finish at once, applying each switch at its time.
    static func drive(
        _ schedule: inout SamplingSchedule,
        switches: [(at: Duration, watched: Bool)],
        until end: Duration
    ) -> [Step] {
        var pending = switches[...]
        var now = Duration.zero
        var steps: [Step] = []
        while now <= end {
            let taken = schedule.steps(at: now)
            for case let .read(source, _) in taken {
                schedule.finishedReading(source, succeeded: true)
            }
            steps += taken
            let wake = schedule.nextWake().map { Duration.seconds($0) }
            if let next = pending.first, wake.map({ next.at <= $0 }) ?? true {
                now = next.at
                schedule.setWatched(next.watched ? [cpu] : [], at: now)
                pending.removeFirst()
                continue
            }
            guard let wake else { break }
            now = wake
        }
        return steps
    }

    static func isWatched(at time: Duration, _ switches: [(at: Duration, watched: Bool)]) -> Bool {
        switches.last { $0.at <= time }?.watched ?? false
    }
}

/// A small, repeatable source of random numbers, so a failing seed can be run again.
struct SeededRandom {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed &* 0x9E37_79B9_7F4A_7C15
    }

    mutating func next(upTo bound: UInt64) -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return (state >> 33) % bound
    }
}

extension SamplingScheduleTests {
    /// A schedule with one source, as the sampler sets it up when it starts.
    static func schedule(
        _ source: MetricSourceID = cpu,
        rule: SamplingRule = .standard,
        isWatched: Bool
    ) -> SamplingSchedule {
        var schedule = SamplingSchedule()
        schedule.set(source, rule: rule, isActive: true, isWatched: isWatched, at: .zero)
        return schedule
    }

    /// Reads that finish at once, as most do, on a slot or extra.
    static func steps(_ schedule: inout SamplingSchedule, at seconds: Double) -> [Step] {
        let now = Duration.milliseconds(Int64(seconds * 1000))
        let steps = schedule.steps(at: now)
        for step in steps {
            switch step {
            case let .read(source, _), let .extraRead(source, _, _):
                schedule.finishedReading(source, succeeded: true, at: now)
            case .missed:
                break
            }
        }
        return steps
    }
}
