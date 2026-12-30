// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightExplain
@testable import SightPresentation
import SightUI
import Testing

/// Which of F3's states the Agents page is, and what each says (views.md §14.5): nothing to list, what could not be
/// read, the rows a long list does not draw, and the crowded form.
@Suite(.hangCeiling)
@MainActor
struct AgentsPageMakerTests {
    nonisolated static let noBots = "Sight's list of agents has no bots yet, so it recognizes none."
    nonisolated static let refused = "Sight couldn't read its list of agents, so it recognizes none."
    nonisolated static let network = "Network visibility is off. Sight finds possible agents by seeing which programs "
        + "talk to model providers. Turn on network visibility to see them."

    /// The connections of the sample day's apps that have no agent inside, with no agent's. What the page says over one
    /// that has, Cursor, is `AgentInsidePagesTests`' to hold.
    static func apps() throws -> [BurstGrouper.Input] {
        try AgentsDay.connections(where: isPlainApp)
    }

    /// Whether it is an app with no agent inside: the registry lists the day's one that has.
    static func isPlainApp(_ subject: Subject) -> Bool {
        guard case .observed = subject.name else { return false }
        return subject.kind == .app
    }

    // MARK: - Nothing to list

    @Test func `with nothing at all the page is Empty`() async throws {
        let list = try await AgentsDay.list(AgentsDay.page(AgentsDay.reading()))
        #expect(list.isEmpty && list.notice == nil && list.footnote == nil)
    }

    @Test func `with apps and no agent, No agents found stands over the Apps row`() async throws {
        let list = try await AgentsDay.list(AgentsDay.page(AgentsDay.reading(inputs: Self.apps())))
        #expect(list.status == "No agents found.")
        #expect(list.footnote == "When you run one, it appears here by itself.")
        #expect(list.others.map(\.kind) == [.apps] && list.agents.isEmpty)
    }

    /// The line about browsers is for the person's own. A browser another account runs is listed as that account's,
    /// by its connections, and the line would say something of an app that is not listed.
    @Test func `another account's browser brings no line about browsers`() async throws {
        func apps(of account: Subject.Account) async throws -> AgentsGroup {
            let inputs = try AgentsDay.connections { $0.kind == .app }.map { input -> BurstGrouper.Input in
                guard case let .connection(record) = input, record.destination.naming == .notKept,
                      account == .another
                else { return input }
                return try .connection(record.madeByAnotherAccount())
            }
            let list = try await AgentsDay.list(AgentsDay.page(AgentsDay.reading(inputs: inputs)))
            return try #require(list.others.first)
        }
        #expect(try await apps(of: .person).note
            == "Sight doesn't keep what the apps on your list of browsers are connected to.")
        let another = try await apps(of: .another)
        #expect(another.note == nil)
        let safari = try #require(another.entries.first { AgentsDay.drawn($0.name) == "Safari" })
        #expect(AgentsDay.drawn(safari.detail)?.hasPrefix("Another account on this Mac · ") == true)
    }

    /// Where an app connected is not kept either when it could not be told from a browser in time. It is told by its
    /// connections, and nothing on the page says that it is a browser, or that one connected.
    @Test func `an app that could not be told from a browser brings no line about browsers`() async throws {
        func apps(_ destination: Destination, of name: String) async throws -> AgentsGroup {
            let inputs = try AgentsDay.connections { $0.kind == .app }.compactMap { input -> BurstGrouper.Input? in
                guard case let .connection(record) = input else { return input }
                if case let .observed(observed) = record.subject.name, observed.untrusted == name {
                    return try .connection(record.going(to: destination))
                }
                return record.destination.naming == .notKept ? nil : input
            }
            let list = try await AgentsDay.list(AgentsDay.page(AgentsDay.reading(inputs: inputs)))
            return try #require(list.others.first)
        }
        let unsure = try await apps(.notKept, of: "Slack")
        #expect(unsure.note == nil)
        let slack = try #require(unsure.entries.first { AgentsDay.drawn($0.name) == "Slack" })
        #expect(AgentsDay.drawn(slack.detail)?.contains(" connections · sent ") == true)
        // Wherever the browser stands among the apps, which come by what they sent.
        var places: Set<Int> = []
        for name in ["Slack", "Mail", "Spotify", "Xcode"] {
            let row = try await apps(.ofBrowser, of: name)
            let note = "Sight doesn't keep what the apps on your list of browsers are connected to."
            #expect(row.note == note, "\(name)")
            try places.insert(#require(row.entries.firstIndex { AgentsDay.drawn($0.name) == name }))
        }
        #expect(places == [0, 1, 2, 3])
    }

    /// Where Sight read nothing as macOS's own, no group is called macOS, as on every day that is only looked at: what
    /// looks like part of it is one entry of the Apps row, and the row is there for that alone.
    @Test func `what only looks like macOS is an entry of the Apps row, and no group is macOS`() async throws {
        func list(_ keeps: (Subject) -> Bool) async throws -> AgentsList {
            let inputs = try AgentsDay.connections(where: keeps).map { input -> BurstGrouper.Input in
                guard case let .connection(record) = input, record.subject.kind == .system else { return input }
                return try .connection(record.attributedByLooks())
            }
            return try await AgentsDay.list(AgentsDay.page(AgentsDay.reading(inputs: inputs)))
        }
        let name = "Software that looks like part of macOS"
        let alone = try await list { $0.kind == .system }
        #expect(alone.others.map(\.kind) == [.apps] && alone.status == "No agents found.")
        #expect(alone.others.first?.title == "Apps (at least 1)")
        #expect(alone.others.first?.entries.map { AgentsDay.drawn($0.name) } == [name])
        let together = try await list { $0.kind == .system || Self.isPlainApp($0) }
        let apps = try #require(together.others.first)
        #expect(together.others.count == 1 && apps.title == "Apps (at least \(apps.entries.count))")
        #expect(apps.entries.count { AgentsDay.drawn($0.name) == name } == 1)
        #expect(Set(apps.entries.map(\.id)).count == apps.entries.count)
        #expect(!apps.entries.contains { AgentsDay.drawn($0.name) == "macOS" })
    }

    /// F3's Unavailable card stands only where there is nothing to list at all: with apps, its words stand over them.
    @Test(arguments: [
        (AgentsNotice.notVisibleYet, "Agents aren't visible yet."),
        (.registryRefused, refused),
    ])
    func `what cannot be read is the page, or stands over the apps`(notice: AgentsNotice, words: String) async throws {
        let page = await AgentsDay.page(AgentsDay.reading(notices: [notice]))
        #expect(page == .unavailable(AgentsUnavailable(title: words)))
        let list = try await AgentsDay.list(AgentsDay.page(AgentsDay.reading(inputs: Self.apps(), notices: [notice])))
        #expect(list.status == words && list.footnote == nil && list.others.count == 1)
    }

    /// The lead's close-out P1 on the list's view: agents can be seen and none runs, so the page says so, and the
    /// notice under it says what cannot be found.
    @Test func `while only possible agents cannot be found, the page is Empty with the notice under it`() async throws {
        let notices: Set<AgentsNotice> = [.possibleAgentsNeedNetworkVisibility]
        let empty = try await AgentsDay.list(AgentsDay.page(AgentsDay.reading(notices: notices)))
        #expect(empty.isEmpty && empty.notice == Self.network)
        let apps = try await AgentsDay.list(
            AgentsDay.page(AgentsDay.reading(inputs: Self.apps(), notices: notices))
        )
        #expect(apps.status == "No agents found." && apps.notice == Self.network)
        // Where nothing is recognized at all, that alone is said.
        let both = await AgentsDay.page(AgentsDay.reading(notices: notices.union([.registryRefused])))
        #expect(both == .unavailable(AgentsUnavailable(title: Self.refused)))
    }

    // MARK: - A session that cannot be right

    /// A session of another account cannot be one of the person's (`../decisions.md` #62 a). It is left out, and with
    /// it gone the page claims neither that no agent was found nor that the list is whole.
    @Test func `with a session left out, no words claim a whole list`() async throws {
        let codex = try AgentsDay.another(like: AgentsDay.session(named: "Codex"))
        let wrong = try OngoingSession(
            subject: Subject(
                id: codex.subject.id, session: codex.subject.session, kind: .agent, name: codex.subject.name,
                basis: codex.subject.basis, account: .another
            ),
            project: codex.project, start: codex.start, activity: codex.activity
        )
        let alone = await AgentsDay.page(AgentsDay.reading([wrong]))
        #expect(alone == .unavailable(AgentsUnavailable(title: "Agents aren't visible yet.")))
        let list = try await AgentsDay.list(AgentsDay.page(AgentsDay.reading([wrong, codex])))
        #expect(list.agents.count == 1 && list.footnote == nil)
        let whole = try await AgentsDay.list(AgentsDay.page(AgentsDay.reading([codex])))
        #expect(whole.footnote == "Bots and other agents appear here when they run.")
    }

    // MARK: - With rows

    @Test func `under the rows stand what could not be read and that no bot is recognized`() async throws {
        let sessions = try AgentsDay.sessions(2, like: "Codex")
        func list(_ recognizesBots: Bool, _ notices: Set<AgentsNotice>) async throws -> AgentsList {
            try await AgentsDay.list(AgentsDay.page(
                AgentsDay.reading(sessions, recognizesBots: recognizesBots, notices: notices)
            ))
        }
        let plain = try await list(true, [])
        #expect(plain.footnote == nil && plain.notice == nil)
        let noBots = try await list(false, [])
        #expect(noBots.footnote == Self.noBots && noBots.notice == nil && noBots.bots.isEmpty)
        let offNetwork = try await list(false, [.possibleAgentsNeedNetworkVisibility])
        #expect(offNetwork.footnote == Self.noBots && offNetwork.notice == Self.network)
        // Nothing is recognized, which says the bots too.
        let refused = try await list(false, [.registryRefused])
        #expect(refused.footnote == nil && refused.notice == Self.refused)
    }

    /// F3's Very little is a list of one row, whatever kind it is: two rows are not very little.
    @Test func `the line for a list of one row counts the possible agents`() async throws {
        let agent = try AgentsDay.sessions(1, like: "Codex")
        let words = "Bots and other agents appear here when they run."
        for (sessions, possible, line) in [(agent, 0, words), ([], 1, words), (agent, 1, nil), ([], 2, nil)] {
            let reading = try AgentsDay.reading(sessions, possible: AgentsDay.possible(possible))
            let list = try await AgentsDay.list(AgentsDay.page(reading))
            #expect(list.footnote == line, "\(sessions.count) sessions and \(possible) possible agents")
        }
    }

    /// Nothing says how far such a reading's streams were read, so no quiet is known, and no row says that one is idle
    /// or working. The clock is never taken for it.
    @Test func `a reading that does not say how far it was read calls no session idle or working`() async throws {
        let sessions = try AgentsDay.sessions(1, like: "Codex") + AgentsDay.sessions(1, like: "Claude Code")
        func states(_ watermark: Watermark?) async throws -> [String?] {
            let list = try await AgentsDay.list(AgentsDay.page(AgentsDay.reading(sessions, watermark: watermark)))
            return list.agents.map { AgentsDay.drawn($0.state) }
        }
        let read = try await states(DemoActivity.watermark(at: AgentsDay.now))
        #expect(read.count == 2 && read.first == "Working for 50 min", "\(read)")
        #expect(read.last??.hasPrefix("Idle ") == true, "\(read)")
        let unread = try await states(nil)
        #expect(unread.count == 2 && unread.allSatisfy { $0?.hasPrefix("Running for ") == true }, "\(unread)")
    }

    @Test func `possible agents alone are never called agents`() async throws {
        let list = try await AgentsDay.list(AgentsDay.page(AgentsDay.reading(possible: AgentsDay.possible(2))))
        #expect(list.status == "2 programs may be agents.")
        #expect(list.possibleAgents.count == 2 && list.agents.isEmpty && list.footnote == nil)
    }

    @Test(arguments: [false, true])
    func `the banner says when the Mac is offline`(isOffline: Bool) async throws {
        let few = try AgentsDay.reading(AgentsDay.sessions(1, like: "Codex"))
        #expect(try await AgentsDay.list(AgentsDay.page(few, isOffline: isOffline)).isOffline == isOffline)
        let many = try AgentsDay.reading(AgentsDay.sessions(13, like: "Codex"))
        #expect(try await AgentsDay.crowd(AgentsDay.page(many, isOffline: isOffline)).isOffline == isOffline)
    }

    // MARK: - The rows a list does not draw

    /// The view draws 50 rows: the agents, then the possible agents, then the bots. The line for the rest says when a
    /// possible agent or a row that can be reached is among them (the lead's close-out P5).
    @Test func `the line for the rest says what is among the rows not drawn`() async throws {
        let bot = try AgentsDay.session(named: "OpenClaw")
        let reachable = try AgentsDay.another(like: bot, exposure: .known(.anyDeviceOnYourNetwork))
        let calm = try AgentsDay.another(like: bot)
        let agent = try AgentsDay.sessions(1, like: "Codex")
        func rest(_ sessions: [OngoingSession], possible: Int) async throws -> String? {
            let list = try await AgentsDay.list(
                AgentsDay.page(AgentsDay.reading(sessions, possible: AgentsDay.possible(possible)))
            )
            let rows = list.agents.count + list.possibleAgents.count + list.bots.count
            #expect(rows == sessions.count + possible)
            return list.rest
        }
        #expect(try await rest(agent + [calm], possible: 48) == nil)
        #expect(try await rest(agent + [calm], possible: 49) == "1 more row isn't shown.")
        #expect(try await rest(agent + [reachable], possible: 49)
            == "1 more row isn't shown. It's reachable from your network.")
        #expect(try await rest(agent, possible: 51) == "2 more rows aren't shown. Some are possible agents.")
        #expect(try await rest(agent + [reachable], possible: 51)
            == "3 more rows aren't shown. Some are possible agents. Some are reachable from your network.")
    }

    // MARK: - The crowded form

    @Test func `past twelve agents and bots the page is the crowded form, in groups`() async throws {
        let codex = try AgentsDay.sessions(10, like: "Codex")
        let bots = try AgentsDay.sessions(2, like: "OpenClaw")
        let twelve = await AgentsDay.page(AgentsDay.reading(codex + bots))
        #expect(try AgentsDay.list(twelve).agents.count == 10)
        let claude = try AgentsDay.sessions(3, like: "Claude Code")
        let page = try await AgentsDay.page(AgentsDay.reading(
            codex + bots + claude,
            possible: AgentsDay.possible(2),
            recognizesBots: false,
            notices: [.possibleAgentsNeedNetworkVisibility]
        ))
        let crowd = try AgentsDay.crowd(page)
        #expect(crowd.filter == nil && crowd.count == "15 of 15 agents and bots")
        #expect(crowd.groups.map { [$0.title, $0.count] } == [
            ["Working", "3 of 3"], ["Idle", "10 of 10"], ["Bots", "2 of 2"], ["Possible agents", "2 of 2"],
        ])
        #expect(crowd.groups.last?.rows.allSatisfy { $0.kind == .possibleAgent } == true)
        #expect(crowd.notice == Self.network + " " + Self.noBots, "the crowded form has no closing line")
    }
}
