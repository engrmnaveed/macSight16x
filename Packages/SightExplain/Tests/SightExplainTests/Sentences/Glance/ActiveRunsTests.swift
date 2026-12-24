// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// Which agents and bots Glance and the Now view list, in which order, and the line that stands for the rest (A3, B1,
/// F1).
struct ActiveRunsTests {
    /// A run that began at 09:12, or at `start`, in a group, as the Agents list gives it.
    static func listed(
        _ name: String,
        _ group: AgentGroup = .working,
        project: String? = "acme-api",
        reached: Bool = true,
        start: Date = SampleTime.at(9, 12)
    ) throws -> ListedRun {
        let activity: AgentRun.Activity = switch group {
        case .working, .bots: .working
        case .idle: try .idle(since: SampleTime.at(9, 40), activeToday: Agents.exact(.seconds(10 * 60)))
        case .running: .notCovered
        }
        let run = try Agents.run(
            Agents.observed(name, kind: group == .bots ? .bot : .agent),
            project: project.map { .named(ObservedString($0), parent: nil) } ?? .none,
            start: .began(start),
            activity: activity
        )
        #expect(AgentGroup(run) == group)
        return try ListedRun(run: run, totals: reached ? Agents.totals(6, sent: 100) : nil, tellApart: nil)
    }

    static func runs(
        _ listed: [ListedRun],
        in place: StatusSentence.Place = .glance,
        isOffline: Bool = false
    ) -> ActiveRuns {
        ActiveRuns(
            listed,
            today: ActorsToday([Marks.watermark(0)]),
            isOfLooks: false,
            isOffline: isOffline,
            now: SampleTime.now,
            in: place,
            context: AgentsWords.context
        )
    }

    static func names(_ runs: ActiveRuns) -> [String] {
        runs.rows.map(\.name.text)
    }

    // MARK: The order

    /// A3's order: a bot, which is always on, stands before an agent that is idle.
    @Test func `in Glance the agents working come first, then running, then the bots, then those idle`() throws {
        let listed = try [
            Self.listed("w-one"), Self.listed("w-two"), Self.listed("idle-one", .idle), Self.listed("bot-one", .bots),
        ]
        #expect(Self.names(Self.runs(listed)) == ["w-one", "w-two", "bot-one", "idle-one"])
        let running = try [Self.listed("idle-one", .idle), Self.listed("r-one", .running), Self.listed("b", .bots)]
        #expect(Self.names(Self.runs(running)) == ["r-one", "b", "idle-one"])
    }

    /// Its card is "Working now", so an agent known to be idle is in neither its rows nor its line (B1 leaves Codex
    /// out).
    @Test func `the Now view leaves out the agents that are idle`() throws {
        let listed = try [
            Self.listed("w"), Self.listed("i", .idle), Self.listed("r", .running), Self.listed("b", .bots),
        ]
        let runs = Self.runs(listed, in: .window)
        #expect(Self.names(runs) == ["w", "r", "b"])
        #expect(runs.more == nil)
        #expect(try Self.runs([Self.listed("i", .idle)], in: .window).rows.isEmpty)
    }

    // MARK: The rest

    @Test func `four rows at most, and no line while every one shows`() throws {
        let four = try (1 ... 4).map { try Self.listed("agent-\($0)") }
        #expect(Self.runs(four).rows.count == 4 && Self.runs(four).more == nil)
        #expect(Self.runs([]).rows.isEmpty && Self.runs([]).more == nil)
        let five = try four + [Self.listed("agent-5")]
        #expect(Self.runs(five).rows.count == 4)
        #expect(Self.runs(five).more?.text == "1 more agent")
        #expect(Self.runs(five, in: .window).more?.text == "1 more agent")
    }

    @Test(arguments: [
        (5, 3, "5 more agents and 3 bots"), (5, 1, "5 more agents and 1 bot"), (1, 3, "1 more agent and 3 bots"),
        (1, 1, "1 more agent and 1 bot"), (5, 0, "5 more agents"), (0, 3, "3 more bots"), (0, 1, "1 more bot"),
        (1200, 0, "1,200 more agents"),
    ])
    func `the line counts the agents and the bots that do not show`(agents: Int, bots: Int, words: String) throws {
        // Four rows of what comes first, so that what is left is the counts given.
        let first: AgentGroup = agents > 0 ? .working : .bots
        let listed = try (0 ..< 4 + (first == .working ? agents : bots)).map { try Self.listed("n-\($0)", first) }
            + (first == .working ? (0 ..< bots).map { try Self.listed("b-\($0)", .bots) } : [])
        #expect(Self.runs(listed).more?.text == words)
    }

    /// F1, Very much: "Four rows at most, then one line for the rest."
    @Test func `the line of many is the frame's and the guide's`() throws {
        let listed = try (1 ... 9).map { try Self.listed("agent-\($0)") }
            + (1 ... 3).map { try Self.listed("bot-\($0)", .bots) }
        let line = try #require(Self.runs(listed).more).text
        #expect(try Frames.draws(line, in: "F1-Glance-states.dc.html"))
        #expect(try CopyGuide.table(after: "**State sheets.**").contains { $0.last?.hasPrefix("\(line) · ") == true })
    }

    // MARK: What opens a row

    @Test func `a row opens to what it reached, and one that reached nothing opens to nothing`() throws {
        let labels = try #require(Self.runs([Self.listed("agent-a")]).rows.first?.opens)
        #expect(labels.show.text == "Show what agent-a is talking to")
        #expect(labels.hide.text == "Hide what agent-a is talking to")
        #expect(try Self.runs([Self.listed("quiet", reached: false)]).rows.first?.opens == nil)
        #expect(try Self.runs([Self.listed("w")], in: .window).rows.first?.opens == nil, "a row of Now does not open")
    }

    /// F1: two rows of one agent are told apart by their projects, and only those.
    @Test func `rows with one name say their project, and the others do not`() throws {
        let rows = try Self.runs([
            Self.listed("agent-a", project: "acme-api"), Self.listed("agent-a", project: "billing-service"),
            Self.listed("agent-a", project: nil), Self.listed("agent-b"),
        ]).rows
        #expect(rows.map { $0.opens?.show.text } == [
            "Show what agent-a is talking to in acme-api", "Show what agent-a is talking to in billing-service",
            "Show what agent-a is talking to", "Show what agent-b is talking to",
        ])
        #expect(rows.first?.opens?.hide.text == "Hide what agent-a is talking to in acme-api")
        // One whose name is alone among the rows is told apart by it, whoever is in the line for the rest.
        let five = try (1 ... 4).map { try Self.listed("agent-\($0)") } + [Self.listed("agent-1")]
        #expect(Self.runs(five).rows.first?.opens?.show.text == "Show what agent-1 is talking to")
    }

    /// Two sessions of one agent in one project, or in none, have the same words: a number tells their buttons apart,
    /// by which began first, so that it stays with its row when the rows change places.
    @Test func `rows with one name and one project are numbered, the first to begin first`() throws {
        let early = try Self.listed("agent-a", start: SampleTime.at(8, 0))
        let late = try Self.listed("agent-a", start: SampleTime.at(9, 0))
        let elsewhere = try Self.listed("agent-a", project: "billing-service")
        let words = "what agent-a is talking to in acme-api"
        for (rows, numbers) in [([early, late, elsewhere], [1, 2]), ([late, early, elsewhere], [2, 1])] {
            let opens = Self.runs(rows).rows.map(\.opens)
            #expect(opens.map { $0?.show.text } == numbers.map { "Show \(words), \($0) of 2" }
                + ["Show what agent-a is talking to in billing-service"])
            #expect(opens.first??.hide.text == "Hide \(words), \(numbers[0]) of 2")
        }
        let none = try [9, 8, 7].map { try Self.listed("agent-a", project: nil, start: SampleTime.at($0, 0)) }
        #expect(Self.runs(none, isOffline: true).rows.map { $0.opens?.show.text } == [3, 2, 1].map {
            "Show what agent-a was talking to, \($0) of 3"
        })
    }

    /// Whatever the rows are, no two buttons have the same words. Two that began at one moment are told apart too, the
    /// same way in whatever order they come.
    @Test func `no two buttons have the same words`() throws {
        let start = SampleTime.at(9, 0)
        let two = try (1 ... 2).map { _ in try Self.listed("agent-a", start: start) }
        func words(_ rows: [ListedRun]) -> [SessionID?: String] {
            Dictionary(uniqueKeysWithValues: Self.runs(rows).rows.map {
                ($0.listed.run.subject.session, $0.opens?.show.text ?? "")
            })
        }
        #expect(Set(words(two).values).count == 2)
        #expect(words(two) == words(two.reversed()))
        // One that opens to nothing has no button, so it is not counted among them.
        let quiet = try Self.listed("agent-a", reached: false, start: start)
        #expect(words([two[0], quiet]).values.sorted() == ["", "Show what agent-a is talking to in acme-api"])
    }

    /// F1, Offline; and the same while the connections are read less far than now, when nobody is said to be talking.
    @Test func `what a row opens to is in the past while nothing can be said of now`() throws {
        let listed = try [Self.listed("agent-a"), Self.listed("agent-a", project: "billing-service")]
        let offline = Self.runs(listed, isOffline: true).rows
        #expect(offline.map { $0.opens?.show.text } == [
            "Show what agent-a was talking to in acme-api", "Show what agent-a was talking to in billing-service",
        ])
        #expect(offline.first?.opens?.hide.text == "Hide what agent-a was talking to in acme-api")
        let behind = ActiveRuns(
            [listed[0]],
            today: ActorsToday([Marks.watermark(0)], dayStart: Clock.start, at: Clock.at(121)),
            isOfLooks: false,
            isOffline: false,
            now: SampleTime.now,
            in: .glance,
            context: AgentsWords.context
        )
        #expect(behind.rows.first?.opens?.show.text == "Show what agent-a was talking to")
        #expect(behind.rows.first?.opens?.hide.text == "Hide what agent-a was talking to")
    }
}
