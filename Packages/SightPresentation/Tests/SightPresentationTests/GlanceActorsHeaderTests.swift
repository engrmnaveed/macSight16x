// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
@testable import SightPresentation
import SightUI
import SightVitals
import Testing

/// What Glance's header says of a day (copy guide §4; views.md §16.3): which kind of day it is, how many agents it
/// counts, and what it never says.
@Suite(.hangCeiling)
@MainActor
struct GlanceActorsHeaderTests {
    static func status(
        _ reading: GivenDay?,
        at moment: Date = AgentsDay.now,
        connectivity: NetworkConnectivity? = .connected,
        holds: Int? = nil,
        context: SentenceContext? = ActivityDemoTests.context
    ) async throws -> GlanceStatus {
        let header = if let reading {
            await GlanceDay.read(reading, at: moment).header
        } else {
            GlanceActorsHeader?.none
        }
        return try GlanceStatus(
            header,
            connectivity: connectivity,
            holds: holds.map { try StatusFacts.Holds(count: $0, first: nil) },
            now: moment,
            context: context
        )
    }

    // MARK: The three kinds of day

    /// Bots are not counted, and Codex is idle (copy guide §8).
    @Test func `the sample day is quiet, with its agents that work`() async throws {
        let status = try await Self.status(GlanceDay.reading())
        #expect(status == GlanceStatus(sentence: "All quiet.", detail: "2 agents working."))
    }

    /// The same three agents and the bot, only looked at: every agent runs, and nothing tells whether one works.
    @Test func `on a day of looks the vitals are live and the agents run`() async throws {
        let status = try await Self.status(GlanceDay.looked())
        #expect(status == GlanceStatus(sentence: "Vitals are live.", detail: "3 agents running."))
    }

    /// It is the day that says that connections are only looked at, and never the rows. With no agent and no bot on it
    /// a look can still have missed what was online, so nothing says that all is quiet.
    @Test func `on a day of looks with no agent the vitals are live, and nothing is quiet`() async throws {
        let apps = try AgentsDay.connections { $0.kind != .agent && $0.kind != .bot }
        #expect(!apps.isEmpty)
        for connections in [[], apps] {
            let day = AgentsDay.given(connections)
            let looked = try GlanceDay.looked(day)
            #expect(try await Self.status(looked) == GlanceStatus(sentence: "Vitals are live.", detail: nil))
            #expect(try await Self.status(day) == GlanceStatus(sentence: "All quiet.", detail: nil), "told of all")
        }
    }

    /// Before the first read, and in a build with no source of connections, which has nothing to word a day with.
    @Test func `with no day read the vitals are live, and that is all`() async throws {
        let live = GlanceStatus(sentence: "Vitals are live.", detail: nil)
        #expect(try await Self.status(nil) == live)
        #expect(try await Self.status(nil, context: nil) == live)
    }

    // MARK: Offline

    @Test func `offline takes the place of the agents on every day`() async throws {
        let offline = "This Mac is offline."
        let days = try [
            (GlanceDay.reading(), "All quiet."), (GlanceDay.looked(), "Vitals are live."), (nil, "Vitals are live."),
        ]
        for (reading, sentence) in days {
            let status = try await Self.status(reading, connectivity: .notConnected)
            #expect(status == GlanceStatus(sentence: sentence, detail: offline))
        }
    }

    // MARK: What is not known

    /// Read more than two minutes less far than now, nothing is said of what goes on now, on either kind of day.
    @Test func `while the connections are behind no agent is counted and nothing is quiet`() async throws {
        let behind = Observed.known(AgentsDay.at(9, 30))
        let whole = try GlanceDay.reading(GlanceDay.reading(), connectionsThrough: behind)
        #expect(try await Self.status(whole)
            == GlanceStatus(sentence: "Sight can't tell right now if all is quiet.", detail: nil))
        let looked = try GlanceDay.reading(GlanceDay.looked(), connectionsThrough: behind)
        #expect(try await Self.status(looked) == GlanceStatus(sentence: "Vitals are live.", detail: nil))
    }

    /// A source that has stopped gives the same reading each time, and by that reading's own now nothing is behind. It
    /// is the reader's clock that tells, for the header as for the rows (views.md §14.5).
    @Test func `a source that stands still is behind by the reader's clock, and then nothing is quiet`() async throws {
        let (whole, looked) = try (GlanceDay.reading(), GlanceDay.looked())
        let vitals = "Vitals are live."
        let last = AgentsDay.now.addingTimeInterval(120)
        #expect(try await Self.status(whole, at: last)
            == GlanceStatus(sentence: "All quiet.", detail: "2 agents working."))
        #expect(try await Self.status(looked, at: last) == GlanceStatus(sentence: vitals, detail: "3 agents running."))
        for late in [121.0, 86400] {
            let moment = AgentsDay.now.addingTimeInterval(late)
            #expect(try await Self.status(whole, at: moment)
                == GlanceStatus(sentence: "Sight can't tell right now if all is quiet.", detail: nil))
            #expect(try await Self.status(looked, at: moment) == GlanceStatus(sentence: vitals, detail: nil))
        }
    }

    /// That an agent runs is told by the processes: read two hours less far, one that is counted may be gone, however
    /// far the connections were read.
    @Test func `while the processes are behind no agent is counted either`() async throws {
        let (now, behind) = (Observed.known(AgentsDay.now), Observed.known(AgentsDay.at(8, 2)))
        for processes in [behind, .unknown(.notReported)] {
            for (reading, sentence) in try [
                (GlanceDay.looked(), "Vitals are live."),
                (GlanceDay.reading(), "Sight can't tell right now if all is quiet."),
            ] {
                let read = GlanceDay.reading(reading, connectionsThrough: now, processesThrough: processes)
                #expect(try await Self.status(read) == GlanceStatus(sentence: sentence, detail: nil))
            }
        }
    }

    /// With the connections never read, or a source that cannot look, no row lists the agents, so none is counted.
    @Test func `while no connection was read no agent is counted`() async throws {
        for reason in UnknownReason.allCases {
            let looked = try GlanceDay.reading(GlanceDay.looked(), connectionsThrough: .unknown(reason))
            #expect(try await Self.status(looked) == GlanceStatus(sentence: "Vitals are live.", detail: nil))
            let whole = try GlanceDay.reading(GlanceDay.reading(), connectionsThrough: .unknown(reason))
            #expect(try await Self.status(whole).sentence == "Sight can't tell right now if all is quiet.")
        }
    }

    /// A stretch in which a stream could not observe stops "All quiet." while it lasts, however far the streams were
    /// read, and leaves it standing once it is over.
    @Test func `while a stream cannot observe nothing is quiet`() async throws {
        for stream in StreamKind.allCases {
            let lasting = try GlanceDay.reading().with { day in
                try day.inputs.append(AgentsDay.gap(in: stream, from: AgentsDay.at(9, 50), to: AgentsDay.now))
            }
            #expect(try await Self.status(lasting).sentence == "Sight can't tell right now if all is quiet.")
            let over = try GlanceDay.reading().with { day in
                try day.inputs.append(AgentsDay.gap(in: stream, from: AgentsDay.at(9, 50), to: AgentsDay.at(9, 55)))
            }
            #expect(try await Self.status(over).sentence == "All quiet.")
        }
    }

    // MARK: What waits for the person

    /// Ruling R3 (b) on M2-14: the header never contradicts a prompt on the screen, whatever feeds the day.
    @Test func `what waits comes before everything else on every day`() async throws {
        for reading in try [GlanceDay.reading(), GlanceDay.looked(), nil] {
            #expect(try await Self.status(reading, holds: 1)
                == GlanceStatus(sentence: "One thing needs you now.", detail: nil))
        }
        #expect(try await Self.status(GlanceDay.reading(), holds: 2).sentence == "2 things need you now.")
    }

    // MARK: What it never says

    /// A day of looks, and a build that reads nothing, never lead to the words of a day on which Sight sees every
    /// connection, or could stop one. Nor is anybody said to keep the Mac busy before the load is told by actor
    /// (M2-15), on any day.
    @Test func `a day that is only looked at never claims more`() async throws {
        let looked = try GlanceDay.looked()
        let days = try [
            looked, GlanceDay.looked(at: AgentsDay.at(8, 30)),
            GlanceDay.reading(looked, connectionsThrough: .known(AgentsDay.at(9, 0))),
            GlanceDay.reading(looked, connectionsThrough: .unknown(.notCovered)), nil,
        ]
        for reading in days {
            for connectivity in [NetworkConnectivity.connected, .notConnected, nil] {
                let status = try await Self.status(reading, connectivity: connectivity)
                let words = [status.sentence, status.detail ?? ""].joined(separator: " ")
                for claim in ["quiet", "working", "Protection", "turn", "Turn", "at least", "Busy"] {
                    #expect(!words.contains(claim), "\(words)")
                }
            }
        }
        #expect(try await !Self.status(GlanceDay.reading()).sentence.contains("Busy"))
    }
}
