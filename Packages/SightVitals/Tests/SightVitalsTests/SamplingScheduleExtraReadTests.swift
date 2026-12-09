// SPDX-License-Identifier: Apache-2.0

@testable import SightVitals
import Testing

/// Extra reads a source asks for when something it watches has changed. The schedule is pure, so these tests drive
/// it by hand with exact times, in seconds since the sampler started.
struct SamplingScheduleExtraReadTests {
    typealias Schedule = SamplingScheduleTests

    static let cpu = Schedule.cpu

    static func at(_ seconds: Double) -> Duration {
        .milliseconds(Int64(seconds * 1000))
    }

    @Test func `an extra read comes at the second asked for, and the source's own slots stay where they were`() {
        var schedule = Schedule.schedule(isWatched: false)
        #expect(Schedule.steps(&schedule, at: 0) == [.read(Self.cpu, slot: 0)])
        // Asked for at 2.3 s, for the next whole second.
        let isAsked = schedule.readSoon(Self.cpu, from: 3)
        #expect(isAsked)
        #expect(schedule.nextWake() == 3)
        #expect(Schedule.steps(&schedule, at: 2.9).isEmpty)

        #expect(schedule.steps(at: .seconds(3)) == [.extraRead(Self.cpu, from: 3, until: 5)])
        // It follows the read at zero without a break, and the slot at five follows it.
        #expect(schedule.continuity(of: Self.cpu) == .init(sincePrevious: .seconds(3), isContinuous: true))
        schedule.finishedReading(Self.cpu, succeeded: true, at: Self.at(3.1))
        #expect(schedule.nextWake() == 5)
        #expect(schedule.steps(at: .seconds(5)) == [.read(Self.cpu, slot: 5)])
        #expect(schedule.continuity(of: Self.cpu) == .init(sincePrevious: .seconds(2), isContinuous: true))
    }

    @Test func `an extra read that falls on a slot is that slot's read, one read and not two`() {
        var schedule = Schedule.schedule(isWatched: false)
        _ = Schedule.steps(&schedule, at: 0)
        schedule.readSoon(Self.cpu, from: 5)
        #expect(Schedule.steps(&schedule, at: 5) == [.read(Self.cpu, slot: 5)])
        #expect(schedule.nextWake() == 10)
        #expect(Schedule.steps(&schedule, at: 6).isEmpty)
    }

    @Test func `a source is read at most once in any second, and many asks before the read are one read`() {
        var schedule = Schedule.schedule(isWatched: false)
        _ = Schedule.steps(&schedule, at: 0)
        // Asked for within the second the source was just read in: the read waits for the next second.
        for _ in 0 ..< 1000 {
            schedule.readSoon(Self.cpu, from: 0)
        }
        #expect(schedule.nextWake() == 1)
        #expect(Schedule.steps(&schedule, at: 1) == [.extraRead(Self.cpu, from: 1, until: 5)])
        schedule.readSoon(Self.cpu, from: 1)
        #expect(schedule.nextWake() == 2)
        #expect(Schedule.steps(&schedule, at: 1.5).isEmpty)
        #expect(Schedule.steps(&schedule, at: 2) == [.extraRead(Self.cpu, from: 2, until: 5)])
        #expect(Schedule.steps(&schedule, at: 3).isEmpty)
    }

    @Test func `an extra read asked for while a read runs comes at the second after that read ends`() {
        var schedule = Schedule.schedule(isWatched: false)
        #expect(schedule.steps(at: .zero) == [.read(Self.cpu, slot: 0)])
        // The read at zero is still running: it may have looked before the change, so it does not count.
        schedule.readSoon(Self.cpu, from: 1)
        #expect(schedule.nextWake() == 5)
        #expect(schedule.steps(at: .seconds(1)).isEmpty)
        schedule.finishedReading(Self.cpu, succeeded: true, at: Self.at(1.4))
        #expect(schedule.nextWake() == 2)
        #expect(schedule.steps(at: .seconds(2)) == [.extraRead(Self.cpu, from: 2, until: 5)])
    }

    @Test func `nothing is asked of a source that is not read now, and a stop drops what was asked`() {
        var schedule = SamplingSchedule()
        let slow = SamplingRule(whileWatched: .seconds(5), otherwise: nil)
        schedule.set(Self.cpu, rule: slow, isActive: true, isWatched: false, at: .zero)
        let isAskedWhileNotRead = schedule.readSoon(Self.cpu, from: 1)
        #expect(!isAskedWhileNotRead)
        #expect(schedule.nextWake() == nil)
        let isAskedOfNoSource = schedule.readSoon("unknown", from: 1)
        #expect(!isAskedOfNoSource)

        var stopping = Schedule.schedule(isWatched: false)
        _ = Schedule.steps(&stopping, at: 0)
        let isAskedBeforeStop = stopping.readSoon(Self.cpu, from: 3)
        #expect(isAskedBeforeStop)
        stopping.set(Self.cpu, rule: .standard, isActive: false, isWatched: false, at: Self.at(2))
        #expect(stopping.nextWake() == nil)
        stopping.set(Self.cpu, rule: .standard, isActive: true, isWatched: false, at: Self.at(2.5))
        #expect(Schedule.steps(&stopping, at: 3).isEmpty)
        #expect(stopping.nextWake() == 5)
    }

    @Test func `an extra read that fails breaks the line to the next read, as a failed slot does`() {
        var schedule = Schedule.schedule(isWatched: false)
        _ = Schedule.steps(&schedule, at: 0)
        schedule.readSoon(Self.cpu, from: 3)
        #expect(schedule.steps(at: .seconds(3)) == [.extraRead(Self.cpu, from: 3, until: 5)])
        schedule.finishedReading(Self.cpu, succeeded: false, at: Self.at(3.1))
        #expect(schedule.steps(at: .seconds(5)) == [.read(Self.cpu, slot: 5)])
        #expect(schedule.continuity(of: Self.cpu) == .init(sincePrevious: .seconds(5), isContinuous: false))
    }
}
