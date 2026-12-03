// SPDX-License-Identifier: Apache-2.0

@testable import SightVitals
import Testing

/// How each read follows the source's previous one: the time between them, and whether anything came between.
struct SamplingScheduleContinuityTests {
    typealias Continuity = SamplingSchedule.Continuity

    /// Starts reads at a time and returns how the source's read follows its previous one, finishing it as told.
    static func read(
        _ schedule: inout SamplingSchedule,
        at seconds: Double,
        succeeding: Bool = true
    ) -> Continuity? {
        _ = schedule.steps(at: .milliseconds(Int64(seconds * 1000)))
        let continuity = schedule.continuity(of: SamplingScheduleTests.cpu)
        schedule.finishedReading(SamplingScheduleTests.cpu, succeeded: succeeding)
        return continuity
    }

    @Test func `the first read has no previous one; the next is one interval later`() {
        var schedule = SamplingScheduleTests.schedule(isWatched: false)
        #expect(Self.read(&schedule, at: 0) == Continuity(sincePrevious: nil, isContinuous: false))
        #expect(Self.read(&schedule, at: 5) == Continuity(sincePrevious: .seconds(5), isContinuous: true))
        #expect(schedule.continuity(of: SamplingScheduleTests.cpu) == nil)
    }

    @Test func `a change of rate keeps reads continuous, with the time that passed`() {
        var schedule = SamplingScheduleTests.schedule(isWatched: false)
        _ = Self.read(&schedule, at: 0)
        _ = Self.read(&schedule, at: 10)
        schedule.setWatched([SamplingScheduleTests.cpu], at: .milliseconds(12300))
        #expect(Self.read(&schedule, at: 13) == Continuity(sincePrevious: .seconds(3), isContinuous: true))
        #expect(Self.read(&schedule, at: 14) == Continuity(sincePrevious: .seconds(1), isContinuous: true))
    }

    @Test func `a failed read breaks the line, and the next good read restores it`() {
        var schedule = SamplingScheduleTests.schedule(isWatched: true)
        _ = Self.read(&schedule, at: 0)
        _ = Self.read(&schedule, at: 1, succeeding: false)
        #expect(Self.read(&schedule, at: 2) == Continuity(sincePrevious: .seconds(2), isContinuous: false))
        #expect(Self.read(&schedule, at: 3) == Continuity(sincePrevious: .seconds(1), isContinuous: true))
    }

    @Test func `slots missed while a read ran break the line to the next read`() {
        var schedule = SamplingScheduleTests.schedule(isWatched: true)
        _ = schedule.steps(at: .zero)
        _ = schedule.steps(at: .seconds(1))
        schedule.finishedReading(SamplingScheduleTests.cpu, succeeded: true)
        #expect(Self.read(&schedule, at: 2) == Continuity(sincePrevious: .seconds(2), isContinuous: false))
    }

    @Test func `a late wakeup breaks the line`() {
        var schedule = SamplingScheduleTests.schedule(isWatched: true)
        _ = Self.read(&schedule, at: 0)
        #expect(Self.read(&schedule, at: 3.5) == Continuity(sincePrevious: .milliseconds(3500), isContinuous: false))
    }

    @Test func `time the source was not read breaks the line, and setting it says it stopped`() {
        let rule = SamplingRule(whileWatched: .seconds(1), otherwise: nil)
        var schedule = SamplingScheduleTests.schedule(rule: rule, isWatched: true)
        _ = Self.read(&schedule, at: 0)
        #expect(schedule.setWatched([], at: .milliseconds(500)) == [SamplingScheduleTests.cpu])
        #expect(!schedule.isScheduled(SamplingScheduleTests.cpu))
        #expect(schedule.setWatched([SamplingScheduleTests.cpu], at: .milliseconds(700)).isEmpty)
        #expect(Self.read(&schedule, at: 1) == Continuity(sincePrevious: .seconds(1), isContinuous: false))
    }
}
