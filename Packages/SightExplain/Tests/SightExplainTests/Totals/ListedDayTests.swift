// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The one step from a reading to the day and its rows, which the Agents list, Glance and the Now view share, and what
/// it leaves unsaid while the connections are read less far than now.
struct ListedDayTests {
    typealias Row = ListedRunTests.Row

    /// When the streams of these tests were read through, in seconds.
    static let read = 1000.0

    /// The day of these rows, read through `read` and asked for at a moment of the reader's own.
    static func day(
        _ rows: [Row],
        connections: Observed<Date> = .known(Clock.at(read)),
        processes: Observed<Date> = .known(Clock.at(read)),
        countedSince: Observed<Date> = AgentsReading.countedAllAlong,
        at moment: Double = read
    ) throws -> ListedDay {
        let made = try rows.map(ListedRunTests.session)
        let mark = Watermark(connections: connections, processes: processes, now: Clock.at(read))
        return ListedDay(
            AgentsReading(
                inputs: made.flatMap(\.1) + [.watermark(mark)],
                dayStart: Clock.start,
                connectionsCountedSince: countedSince,
                connections: AgentsReading.knowsAll,
                sessions: SessionsGoingOn(all: made.map(\.0), at: Clock.at(read)),
                treatedAsBrowsers: [],
                recognizesBots: true
            ),
            at: Clock.at(moment)
        )
    }

    /// Something of it was seen just before `read`; one quiet for longer; and a bot.
    static let rows = [
        Row(name: "busy", start: 400, sent: .known(300)),
        Row(name: "quiet", start: 100, active: 500, sent: .known(900)),
        Row(name: "bot", kind: .bot, start: 50),
    ]

    @Test func `the rows, the day and what was left out are of one reading at one moment`() throws {
        let made = try Self.rows.map(ListedRunTests.session)
        let good = try #require(made.first?.0)
        let refused = try OngoingSession(
            subject: Subject(
                id: ActorID(), session: SessionID(), kind: .agent, name: good.subject.name, basis: good.subject.basis,
                account: .another
            ),
            project: .none,
            start: good.start,
            activity: good.activity
        )
        let inputs = made.flatMap(\.1) + [Marks.watermark(Self.read)]
        let reading = AgentsReading(
            inputs: inputs,
            dayStart: Clock.start,
            connectionsCountedSince: AgentsReading.countedAllAlong,
            connections: AgentsReading.knowsAll,
            sessions: SessionsGoingOn(all: made.map(\.0) + [refused], at: Clock.at(Self.read)),
            treatedAsBrowsers: [],
            recognizesBots: true
        )
        let day = ListedDay(reading, at: Clock.at(Self.read))
        let today = ActorsToday(inputs, dayStart: Clock.start, at: Clock.at(Self.read))
        #expect(day.runs == ListedRun.listed(made.map(\.0), today: today, at: Marks.watermark(at: Self.read)).rows)
        #expect(day.runs.map(\.group) == [.working, .idle, .bots])
        #expect(day.refused == 1)
        #expect(day.today.actors == today.actors)
        #expect(day.now == Clock.at(Self.read))
    }

    /// The lead's rulings on M2-14 and on A10: what was open or quiet when the connections were last read may have
    /// changed since. The rule is the one the figures and the line under them have (`ActorsToday.isBehind`).
    @Test func `with the connections read less far than now, no agent is said to be working or idle`() throws {
        #expect(try Self.day(Self.rows, at: 1120).runs.map(\.group) == [.working, .idle, .bots])
        let behind = try Self.day(Self.rows, at: 1121)
        #expect(behind.runs.map(\.group) == [.running, .running, .bots])
        #expect(behind.runs.allSatisfy { $0.run.lastActive == .unknown(.notCovered) })
        let never = try Self.day(Self.rows, connections: .unknown(.notReported))
        #expect(never.runs.map(\.group) == [.running, .running, .bots])
    }

    /// Then a row says only how long each has run, which rests on the processes alone, so the length ends where they
    /// were read through and not where the connections were.
    @Test func `behind, a length ends where the processes were read through`() throws {
        #expect(try Self.day(Self.rows, connections: .known(Clock.at(600))).now == Clock.at(Self.read))
        #expect(try Self.day(Self.rows, connections: .known(Clock.at(600)), at: 5000).now == Clock.at(Self.read))
        #expect(try Self.day(Self.rows, at: 5000).now == Clock.at(Self.read), "a source that stopped stands still")
        let notRead = try Self.day(Self.rows, processes: .unknown(.notCovered), at: 5000)
        #expect(notRead.now == Clock.at(Self.read), "with no processes read, the source's own moment")
        // Not behind, a length ends where both streams were read through, as the idle rule has it.
        #expect(try Self.day(Self.rows, connections: .known(Clock.at(940)), at: 1010).now == Clock.at(940))
        #expect(try Self.day(Self.rows, processes: .known(Clock.at(930)), at: 1010).now == Clock.at(930))
    }

    /// That an agent runs is told by the processes, and that it works by the connections, so who does so now can be
    /// counted only while both were read as far as now, but for the two minutes allowed.
    @Test func `the day is current while both streams were read that far`() throws {
        let short = Observed.known(Clock.at(879))
        for countedSince in [AgentsReading.countedAllAlong, .unknown(.notCovered)] {
            func isCurrent(
                connections: Observed<Date> = .known(Clock.at(Self.read)),
                processes: Observed<Date> = .known(Clock.at(Self.read)),
                at moment: Double = Self.read
            ) throws -> Bool {
                try Self.day(
                    Self.rows, connections: connections, processes: processes, countedSince: countedSince, at: moment
                ).isCurrent
            }
            #expect(try isCurrent() && isCurrent(at: 1120))
            #expect(try !isCurrent(at: 1121))
            #expect(try !isCurrent(connections: short) && !isCurrent(processes: short))
            for reason in UnknownReason.allCases {
                #expect(try !isCurrent(connections: .unknown(reason)) && !isCurrent(processes: .unknown(reason)))
            }
        }
    }

    /// With no watermark nothing says how far the streams were read.
    @Test func `with no watermark no connection is evidence, and the time is the reader's`() throws {
        let made = try Self.rows.map(ListedRunTests.session)
        let day = ListedDay(
            AgentsReading(
                inputs: made.flatMap(\.1), dayStart: Clock.start,
                connectionsCountedSince: AgentsReading.countedAllAlong, connections: AgentsReading.knowsAll,
                sessions: SessionsGoingOn(all: made.map(\.0), at: Clock.at(Self.read)), treatedAsBrowsers: [],
                recognizesBots: true
            ),
            at: Clock.at(Self.read)
        )
        #expect(day.runs.map(\.group) == [.running, .running, .bots])
        #expect(day.now == Clock.at(Self.read) && !day.isCurrent)
    }

    /// It is the source's answer, and never the rows': a day with no connection yet is one all the same.
    @Test func `a day of looks is one whose source counts nothing, and there nobody is working or idle`() throws {
        for reason in [UnknownReason.notCovered, .notReported] {
            for rows in [Self.rows, []] {
                let day = try Self.day(rows, countedSince: .unknown(reason))
                #expect(day.isOfLooks && !day.isBehind)
                #expect(day.runs.allSatisfy { $0.group == .running || $0.group == .bots })
            }
        }
        let unknown = [Row(name: "unknown", sent: .unknown(.notReported))]
        #expect(try !Self.day(unknown).isOfLooks)
        #expect(try !Self.day(Self.rows, countedSince: .known(Clock.at(900))).isOfLooks)
        #expect(try Self.day(Self.rows, countedSince: .unknown(.notCovered), at: 1121).isBehind)
    }

    @Test func `nothing of it is printed`() throws {
        let day = try Self.day([Row(name: "do-not-print")])
        var dumped = ""
        dump(day, to: &dumped)
        #expect(String(describing: day) == ListedDay.placeholder && !dumped.contains("do-not-print"))
    }
}
