// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightExplain
@testable import SightPresentation
import SightUI
import Synchronization
import Testing

/// What the Agents list says when its source is behind, or has stopped: every figure of connections is held against the
/// moment the page was asked for, and the line under the rows says why each is the least there may have been (views.md
/// §14.5, §15.1).
@Suite(.hangCeiling)
@MainActor
struct AgentsReadThroughTests {
    typealias Clock = ActivityFeedTests.Clock

    static let notRead = "Sight hasn't read the latest connections, so some may not be counted."

    /// The line of a page whose connections were read only through a time.
    static func through(_ time: String) -> String {
        "Sight has read connections only through \(time), so any made since then may not be counted."
    }

    /// The sample day at 10:02, whose processes were read until then and whose connections less far.
    static func stopped(through: Observed<Date>) throws -> AgentsReading {
        let reading = try AgentsDay.agents().reading(at: AgentsDay.now)
        let inputs = reading.inputs.filter { input in
            if case .watermark = input {
                false
            } else {
                true
            }
        }
        return AgentsReading(
            inputs: inputs + [.watermark(Watermark(
                connections: through, processes: .known(AgentsDay.now), now: AgentsDay.now
            ))],
            dayStart: reading.dayStart,
            connectionsCountedSince: reading.connectionsCountedSince,
            connections: reading.connections,
            sessions: reading.sessions,
            treatedAsBrowsers: [],
            recognizesBots: reading.recognizesBots
        )
    }

    /// The page a feed makes of a reading at a moment of its own clock.
    static func page(_ reading: AgentsReading, at moment: Date = AgentsDay.now) async -> AgentsPage? {
        let feed = AgentsDay.feed(clock: Clock(moment)) { _ in reading }
        feed.setShown(true)
        await feed.settle()
        return feed.page
    }

    static func totals(_ list: AgentsList) -> [String?] {
        (list.agents + list.bots).map { AgentsDay.drawn($0.totals) }
    }

    // MARK: A source that stops, and one that catches up

    /// Asked again and again, a source that has stopped gives the same thing, its watermark's now with it. The page
    /// tells it by its own clock. The view's minute tick comes a little late each time, and nothing is wrong then.
    @Test func `a source that stopped is behind two reads later, and whole once it has caught up`() async throws {
        let agents = try AgentsDay.agents()
        let clock = Clock(AgentsDay.now)
        let read = Mutex(AgentsDay.now)
        let feed = AgentsDay.feed(clock: clock) { _ in agents.reading(at: read.withLock { $0 }) }
        feed.setShown(true)
        await feed.settle()
        var rows = try [Self.totals(AgentsDay.list(feed.page)).first]
        var lines = try [AgentsDay.list(feed.page).notice]
        for number in 1 ... 3 {
            let moment = AgentsDay.now.addingTimeInterval(Double(number) * 60.5)
            clock.set(moment)
            if number == 3 {
                read.withLock { $0 = moment }
            }
            feed.refresh()
            await feed.settle()
            try rows.append(Self.totals(AgentsDay.list(feed.page)).first)
            try lines.append(AgentsDay.list(feed.page).notice)
        }
        let whole = "14 services, 2 new · sent 3.4 MB"
        #expect(rows == [whole, whole, "At least 14 services, at least 2 new · sent at least 3.4 MB", whole])
        #expect(lines == [nil, nil, Self.through("10:02"), nil])
    }

    @Test func `two hours behind, every figure is at least and one line says why`() async throws {
        let list = try await AgentsDay.list(Self.page(Self.stopped(through: .known(AgentsDay.at(8, 0)))))
        #expect(list.notice == Self.through("08:00"))
        for total in Self.totals(list) {
            let words = try #require(total)
            #expect(words.lowercased().contains("at least ") && words.contains("sent at least "), "\(words)")
        }
        let entries = list.others.flatMap(\.entries).compactMap { AgentsDay.drawn($0.detail) }
        let others = list.others.map(\.summary) + entries
        #expect(others.count > 2 && others.allSatisfy { $0.contains("sent at least ") }, "\(others)")
        // Which sessions there are comes from the process stream, which was read. Whether one works or is idle, and
        // how many apps are online now, is not known.
        #expect(list.agents.count == 3 && list.bots.count == 1)
        #expect(list.status == "3 agents are running. 1 bot is always on.")
        let states = list.agents.compactMap { AgentsDay.drawn($0.state) }
        #expect(states.count == 3 && states.allSatisfy { $0.hasPrefix("Running for ") }, "\(states)")
        #expect(others.allSatisfy { !$0.contains("online now") }, "\(others)")
    }

    @Test func `never read, the line says no time`() async throws {
        let never: [Observed<Date>] = [.unknown(.notReported), .unknown(.notCovered), .known(AgentsDay.at(0, 0))]
        for through in never {
            let list = try await AgentsDay.list(Self.page(Self.stopped(through: through)))
            #expect(list.notice == Self.notRead)
            #expect(Self.totals(list).allSatisfy { $0?.contains("sent at least ") == true })
        }
    }

    // MARK: Where the line stands

    @Test func `the line comes before what the page cannot show, in the list and in the crowded form`() async throws {
        let late = AgentsDay.now.addingTimeInterval(3600)
        let notices: Set<AgentsNotice> = [.possibleAgentsNeedNetworkVisibility]
        let network = AgentsPageMakerTests.network
        let few = try AgentsDay.reading(AgentsDay.sessions(2, like: "Codex"), notices: notices)
        #expect(try await AgentsDay.list(Self.page(few, at: late)).notice == "\(Self.through("10:02")) \(network)")
        #expect(try await AgentsDay.list(Self.page(few)).notice == network)
        let many = try AgentsDay.reading(AgentsDay.sessions(13, like: "Codex"), recognizesBots: false)
        #expect(try await AgentsDay.crowd(Self.page(many, at: late)).notice
            == "\(Self.through("10:02")) \(AgentsPageMakerTests.noBots)")
        #expect(try await AgentsDay.crowd(Self.page(many)).notice == AgentsPageMakerTests.noBots)
    }

    /// An empty list is a claim too, and so is a short one: a possible agent comes onto the page by a connection to a
    /// model provider and by nothing else (`PossibleAgentRule`), so while the connections are behind one may be
    /// missing. The line stands there with no figure for it to be about, under "No agents found." where that is all
    /// there is, for the same times as anywhere else.
    @Test func `an empty list and one of possible agents only have the line for the same times`() async throws {
        let now = AgentsDay.now
        let read: [(through: Observed<Date>, line: String?)] = [
            (.known(now), nil),
            (.known(now.addingTimeInterval(-119)), nil),
            (.known(now.addingTimeInterval(-120)), nil),
            (.known(now.addingTimeInterval(-121)), Self.through("09:59")),
            (.known(AgentsDay.at(0, 0)), Self.notRead),
            (.known(AgentsDay.at(-2, 0)), Self.notRead),
            (.unknown(.notReported), Self.notRead),
            (.unknown(.notCovered), Self.notRead),
        ]
        let marks = read.map { row in
            (mark: Optional(Watermark(connections: row.through, processes: .known(now), now: now)), line: row.line)
        }
        for (mark, line) in marks + [(mark: nil, line: Self.notRead)] {
            let empty = try await AgentsDay.list(Self.page(AgentsDay.reading(watermark: mark)))
            #expect(empty.isEmpty && empty.status == "No agents found.")
            #expect(empty.notice == line, "nothing listed, \(String(describing: mark))")
            let reading = try AgentsDay.reading(possible: AgentsDay.possible(2), watermark: mark)
            let possible = try await AgentsDay.list(Self.page(reading))
            #expect(possible.possibleAgents.count == 2 && possible.agents.isEmpty && possible.others.isEmpty)
            #expect(possible.notice == line, "possible agents only, \(String(describing: mark))")
        }
    }

    @Test func `under No agents found the line comes before what cannot be found, and over apps it stands too`(
    ) async throws {
        let late = AgentsDay.now.addingTimeInterval(3600)
        let hidden = AgentsDay.reading(notices: [.possibleAgentsNeedNetworkVisibility])
        let empty = try await AgentsDay.list(Self.page(hidden, at: late))
        #expect(empty.isEmpty && empty.notice == "\(Self.through("10:02")) \(AgentsPageMakerTests.network)")
        let apps = try AgentsDay.reading(inputs: AgentsPageMakerTests.apps())
        let list = try await AgentsDay.list(Self.page(apps, at: late))
        #expect(list.status == "No agents found." && list.notice == Self.through("10:02"))
        #expect(try await AgentsDay.list(Self.page(apps)).notice == nil)
    }

    /// "Agents aren't visible yet." and that Sight recognizes none claim no list, so nothing is missing from one.
    @Test(arguments: [AgentsNotice.notVisibleYet, .registryRefused])
    func `a page that claims no list has its own words alone, however far behind`(notice: AgentsNotice) async {
        let late = AgentsDay.now.addingTimeInterval(3600)
        #expect(await Self.page(AgentsDay.reading(notices: [notice]), at: late)
            == .unavailable(AgentsUnavailable(notice)))
    }

    /// A possible agent is found by a connection to a model provider, so while the connections are behind one may be
    /// missing, and no words say that the list is whole.
    @Test func `the line that the list is whole is not said while the connections are behind`() async throws {
        let closing = "Bots and other agents appear here when they run."
        for reading in try [
            AgentsDay.reading(AgentsDay.sessions(1, like: "Codex")), AgentsDay.reading(possible: AgentsDay.possible(1)),
        ] {
            #expect(try await AgentsDay.list(Self.page(reading)).footnote == closing)
            let late = AgentsDay.now.addingTimeInterval(121)
            #expect(try await AgentsDay.list(Self.page(reading, at: late)).footnote == nil)
        }
    }

    // MARK: The sample day

    /// Demo mode's source has read its streams through whatever moment it is asked for.
    @Test func `the sample day is never behind`() async throws {
        for moment in [AgentsDay.at(0, 5), AgentsDay.at(3, 10), AgentsDay.at(8, 40), AgentsDay.now] {
            #expect(try await AgentsDay.list(AgentsDay.page(at: moment)).notice == nil, "\(moment)")
        }
    }
}
