// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

/// The app an agent runs inside, on its row in the Agents list and in the header of its page (M2-41): the sample day's
/// own session inside Cursor, and each of its sessions given another host.
@Suite(.hangCeiling)
@MainActor
struct AgentHostTests {
    /// The row and the header the app makes of a session of the sample day, all of whose sessions have this host.
    static func made(
        _ name: String,
        in project: String? = nil,
        inside host: AgentRun.Host
    ) async throws -> (AgentRow, AgentSessionHeader) {
        let day = try AgentsDay.agents().reading(at: AgentsDay.now)
        let list = try await AgentsDay.list(AgentsDay.page(AgentsReading(
            ledger: day.ledger,
            connectionsCountedSince: day.connectionsCountedSince,
            connections: day.connections,
            closed: day.closed,
            sessions: SessionsGoingOn(all: day.sessions.map { $0.inside(host) }, at: AgentsDay.now),
            recognizesBots: day.recognizesBots
        )))
        let session = try SessionPageDay.reading(name, in: project)
        let page = try SessionPageDay.page(session.with(session: session.session.inside(host)))
        let row = (list.agents + list.bots).first { row in
            AgentsDay.drawn(row.name) == name
                && (project == nil || AgentsDay.drawn(row.project)?.hasPrefix(project ?? "") == true)
        }
        return try (#require(row), page.header)
    }

    /// The owner's words (30 December 2026): "Inside Cursor", with the name the registry has for the app, and never "a
    /// program named Cursor". Of its other sessions the sample day does not say what they run inside.
    @Test func `the sample day's session in storefront-web is inside Cursor on its row and its page`() async throws {
        let list = try await AgentsDay.list(AgentsDay.page())
        #expect(list.agents.map { AgentsDay.drawn($0.project) }
            == ["acme-api", "storefront-web · Inside Cursor", "infra-scripts"])
        let row = try #require(list.agents.dropFirst().first)
        #expect(AgentsSpoken.row(row, showsScope: false).label.contains(", “storefront-web” · Inside Cursor, "))
        let header = try SessionPageDay.page(SessionPageDay.reading("Claude Code", in: "storefront-web")).header
        #expect(header.project == row.project && header.name == row.name && header.state == row.state)
        #expect(try AgentsDay.drawn(SessionPageDay.page(SessionPageDay.reading()).header.project) == "acme-api")
    }

    @Test func `the row and the page say the app an agent runs inside, beside its project`() async throws {
        let (row, header) = try await Self.made("Claude Code", inside: .app(ObservedString("Terminal")))
        #expect(AgentsDay.drawn(row.project) == "acme-api · Inside Terminal")
        #expect(row.project?.nameCount == 2 && header.project == row.project)
        #expect(String(SessionHeaderView.line(header).characters) == "acme-api · Inside Terminal · Working for 50 min")
        #expect(AgentsSpoken.row(row, showsScope: false).label.contains(", “acme-api” · Inside Terminal"))
        #expect(SessionSpoken.header(header).label
            == "Claude Code, Agent, “acme-api” · Inside Terminal, Working for 50 min")
        #expect(AgentsSpoken.help(row) == "Claude Code, “acme-api” · Inside Terminal")
    }

    /// `none` is what a host that has exited, and `launchd`, come to (`SessionsGoingOnTests`).
    @Test(arguments: [AgentRun.Host.none, .notKnown])
    func `with nothing to say of the host, neither says anything`(host: AgentRun.Host) async throws {
        let (row, header) = try await Self.made("Claude Code", inside: host)
        #expect(AgentsDay.drawn(row.project) == "acme-api" && header.project == row.project)
        #expect(!AgentsSpoken.row(row, showsScope: false).label.contains("Inside"))
        #expect(!SessionSpoken.header(header).label.contains("Inside"))
    }

    /// The app may have quit since the page was read (the lead's ruling), so neither what is drawn nor what is heard
    /// says it.
    @Test func `a page that stands as it was last read says the project alone`() throws {
        let session = try SessionPageDay.reading("Claude Code")
        let inside = session.session.inside(.app(ObservedString("Terminal")))
        let maker = try SessionPageDay.maker(session.with(session: inside))
        #expect(AgentsDay.drawn(maker.page().header.project) == "acme-api · Inside Terminal")
        let standing = maker.page(standingAt: AgentsDay.now.addingTimeInterval(60))
        #expect(AgentsDay.drawn(standing.header.project) == "acme-api" && standing.notReadAgain != nil)
        #expect(!SessionSpoken.header(standing.header).label.contains("Inside"))
    }

    /// A bot's row has its totals where an agent's has its project (B6).
    @Test func `a bot's row and page have no project, and no app beside it`() async throws {
        let (row, header) = try await Self.made("OpenClaw", inside: .app(ObservedString("Terminal")))
        #expect(row.kind == .bot && row.project == nil && header.project == nil)
    }

    @Test func `the samples of agents inside apps have the words the app makes`() async throws {
        for (project, app, sample) in [
            ("acme-api", "Terminal", AgentsSamples.inTerminal), ("storefront-web", "Xcode", AgentsSamples.inXcode),
        ] {
            let (row, _) = try await Self.made("Claude Code", in: project, inside: .app(ObservedString(app)))
            #expect(sample.project == row.project && sample.state == row.state)
        }
        #expect(SessionSamples.inTerminal.header.project == AgentsSamples.inTerminal.project)
    }
}

private extension OngoingSession {
    /// The same session inside another host.
    func inside(_ host: AgentRun.Host) -> OngoingSession {
        OngoingSession(
            subject: subject, project: project, host: host, start: start, activity: activity,
            latestGapEnd: latestGapEnd, activeToday: activeToday, unattended: unattended, exposure: exposure,
            tellApart: tellApart
        )
    }
}
