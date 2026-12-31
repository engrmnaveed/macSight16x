// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
@testable import SightPresentation
import SightUI
import Testing

/// What the Agents list, Glance and the Now page say where an agent that runs may not be on them, and on a day that
/// came without its connections (views.md §14.5, §16.3, §16.5). Which reason it is, and its words, are
/// `AgentsNotListedTests`' in `SightExplain`; here, that each place says it, where, and never that no agent runs.
@Suite(.hangCeiling)
@MainActor
struct WhoRunsNotKnownTests {
    static let context = ActivityDemoTests.context
    static let clearing = "Today's connections can't be shown yet. Sight is clearing stored data first."
    static let looking = "Sight is still looking, so there may be more."
    static let elsewhere = "1 agent is running in another account on this Mac. Sight lists only yours."

    /// A day with no session, no connection and nothing else on it.
    static func nobody() -> GivenDay {
        AgentsDay.given()
    }

    /// The Now section over a day, read once.
    static func now(
        _ day: GivenDay, isOfLooks: Bool = false, look: NowLastLook = NowLastLook.controlled()
    ) async -> NowStage {
        let stage = NowStage(look: look, isOfLooks: isOfLooks, source: { NowStage.given(day) })
        await stage.connect(.connected)
        await stage.show()
        return stage
    }

    // MARK: Some run that may not be there

    /// The rows stay, and one line under them says why there may be more. Nothing counts them.
    @Test func `under the rows each place says why there may be more`() async throws {
        let cases: [(GivenDay, String)] = try [
            (GivenDay.sample().knowing(firstPassEnded: false), Self.looking),
            (GivenDay.sample().knowing(notStored: 2), "2 more are running that aren't listed yet."),
            (GivenDay.sample().knowing(notStored: 1, areAllRowsRead: false), "An agent is running that isn't listed."),
        ]
        for (day, line) in cases {
            let list = try await AgentsDay.list(AgentsDay.page(day.reading))
            #expect(list.notice == line && list.agents.count == 3)
            let glance = await GlanceDay.read(day)
            #expect(try GlanceDay.list(glance.actors).notice == line)
            #expect(glance.header.agentsWorking == .unknown(.notReported))
            let stage = await Self.now(day)
            #expect(try stage.day().notice == line && stage.day().actors.rows.count == 3)
            #expect(stage.feed.page.status?.detail?.contains("working") == false)
            stage.feed.close()
        }
    }

    /// Those of another account are none of the person's, so the person's are counted.
    @Test func `one in another account is said, and the person's own are counted`() async throws {
        let day = try GivenDay.sample().knowing(inOtherAccounts: 1)
        let line = "1 more is running in another account on this Mac."
        #expect(try await AgentsDay.list(AgentsDay.page(day.reading)).notice == line)
        let glance = await GlanceDay.read(day)
        #expect(try GlanceDay.list(glance.actors).notice == line && glance.header.agentsWorking == .known(2))
        let stage = await Self.now(day)
        #expect(try stage.day().notice == line)
        #expect(stage.feed.page.status?.detail?.hasPrefix("2 agents are working.") == true)
        stage.feed.close()
    }

    // MARK: With no row

    /// A day with nobody listed: the list's card, and the line that Glance and the Now page have.
    struct Nobody {
        let day: GivenDay
        let card: AgentsUnavailable
        let line: String
    }

    static func reasons() -> [Nobody] {
        [
            Nobody(
                day: nobody().knowingNobody(),
                card: AgentsUnavailable(
                    title: "Sight is still looking for agents.",
                    detail: "Sight is checking what runs. Agents show here as it finds them."
                ),
                line: "Sight is still looking for agents."
            ),
            Nobody(
                day: nobody().knowingNobody(hasStopped: true),
                card: AgentsUnavailable(
                    title: "Sight can't tell right now which agents are running.",
                    detail: "Sight has stopped seeing what runs. It tries again by itself."
                ),
                line: "Sight can't tell right now which agents are running."
            ),
            Nobody(
                day: nobody().knowing(notStored: 1),
                card: AgentsUnavailable(
                    title: "An agent is running that isn't listed yet.",
                    detail: "It usually shows here within a minute."
                ),
                line: "An agent is running that isn't listed yet."
            ),
            Nobody(
                day: nobody().knowing(inOtherAccounts: 1),
                card: AgentsUnavailable(title: "No agents found in your account.", detail: elsewhere),
                line: elsewhere
            ),
        ]
    }

    /// "No agents found." and "Nothing yet." are claims. With a reason why an agent may run, none is made.
    @Test func `with nobody listed the reason stands in place of the rows`() async throws {
        for row in Self.reasons() {
            #expect(await AgentsDay.page(row.day.reading) == .unavailable(row.card))
            let glance = try await GlanceDay.list(GlanceDay.read(row.day).actors)
            #expect(glance.rows.isEmpty && glance.notice == row.line)
            let stage = await Self.now(row.day)
            #expect(try stage.day().actors.rows.isEmpty && stage.day().notice == row.line)
            stage.feed.close()
        }
        // The same day with all of it known makes both claims.
        #expect(try await AgentsDay.list(AgentsDay.page(Self.nobody().reading)).status == "No agents found.")
        guard case .empty = await GlanceDay.read(Self.nobody()).actors else {
            Issue.record("Glance says nothing of an empty day")
            return
        }
    }

    /// With apps online and no agent the reason stands over their row, with its second line, and under it what the day
    /// lacks.
    @Test func `over the apps the reason stands in place of No agents found`() async throws {
        let apps = try AgentsDay.given(AgentsPageMakerTests.apps()).knowing(notStored: 1)
        let list = try await AgentsDay.list(AgentsDay.page(apps.reading))
        #expect(list.status == "An agent is running that isn't listed yet." && list.others.map(\.kind) == [.apps])
        #expect(list.footnote == "It usually shows here within a minute." && list.notice == nil)
    }

    // MARK: A day without its connections

    /// Who runs is known all the same. The connections the source was told of before then are not said either.
    @Test(arguments: [false, true])
    func `a day that came without its connections lists who runs, and says why nothing more`(
        isLooked: Bool
    ) async throws {
        let day = try (isLooked ? GlanceDay.looked() : GlanceDay.reading()).closed(.clearing)
        let list = try await AgentsDay.list(AgentsDay.page(day.reading))
        #expect(list.agents.count == 3 && list.bots.count == 1 && list.others.isEmpty)
        #expect(list.notice == Self.clearing && list.footnote == nil)
        let glance = await GlanceDay.read(day)
        let shown = try GlanceDay.list(glance.actors)
        #expect(shown.notice == Self.clearing && shown.rows.count == 4 && shown.online == nil)
        for line in GlanceDay.lines(shown) {
            let line = try #require(line)
            #expect(line.hasPrefix("Running for ") || line.hasPrefix("Always on"), "\(line)")
        }
        #expect(GlanceStatus(
            glance.header, connectivity: .connected, holds: nil, now: AgentsDay.now, context: Self.context
        ) == (isLooked
            ? GlanceStatus(sentence: "Vitals are live.", detail: "3 agents running.")
            : GlanceStatus(sentence: "Sight can't tell right now if all is quiet.", detail: nil)))
    }

    /// The Now page has the agents, and no line, since Activity's day is closed for the same reason. The reason is said
    /// once, and the page is no look: the person saw none of the day's lines.
    @Test func `the Now page lists who runs without a line, and it is no look`() async throws {
        let (day, look) = try (GivenDay.sample().closed(.clearing), NowLastLook.controlled())
        let closed = DaySource.telling { position, moment in
            DayTelling(
                nothingReadOf: NetworkDay.book(), after: position, at: moment, because: .clearing, .names(.exact)
            )
        }
        let reading = day.reading
        let stage = NowStage(look: look, source: {
            NowFeed.Source(
                AgentsSource(browsers: .sampleDay) { _ in reading }, activity: ActivitySampledDayTests.feed(closed),
                sinceLook: closed,
                context: Self.context
            )
        })
        await stage.connect(.connected)
        await stage.show()
        let shown = try stage.day()
        #expect(shown.lines == nil && shown.notice == Self.clearing && shown.actors.rows.count == 4)
        #expect(stage.feed.page.status
            == GlanceStatus(sentence: "Sight can't tell right now if all is quiet.", detail: nil))
        stage.feed.setShown(false)
        #expect(look.moment == nil)
    }

    /// With nobody running either, the reason stands alone: nobody can know that nothing was online.
    @Test func `with nobody running such a day is no empty day`() async throws {
        let day = Self.nobody().closed(.notOpened)
        let why = "Sight couldn't open its stored data. Sight isn't adding to the record, but vitals are still live."
        let glance = try await GlanceDay.list(GlanceDay.read(day).actors)
        #expect(glance.rows.isEmpty && glance.notice == why)
        let list = try await AgentsDay.list(AgentsDay.page(day.reading))
        #expect(list.isEmpty && list.notice == why, "no agent runs, which is known, and why no more is said")
        // Where an agent runs that can't be listed for that reason, the page says both.
        let hidden = await AgentsDay.page(day.knowing(notStored: 1, areAllRowsRead: false).reading)
        #expect(hidden == .unavailable(AgentsUnavailable(
            title: "An agent is running that isn't listed.", note: why
        )))
    }

    // MARK: A session's page

    /// Its header and its lane say what is known, and nothing says that its connections aren't being watched.
    @Test func `the page of a session on such a day says why, and nothing of any connection`() throws {
        typealias Day = SessionPageDay
        let page = try Day.page(Day.reading().with(closed: .clearing))
        #expect(page.notice == Self.clearing && page.ledger == nil)
        guard case let .notWatched(line) = page.timeline?.network else {
            Issue.record("the lane has connections")
            return
        }
        #expect(line == "Today's connections can't be shown yet.")
        #expect(!Day.lines(page).contains { $0.contains("Anthropic") || $0.contains("watch") })
    }

    // MARK: A day that could not be read

    @Test func `where the source gives nothing each place says that it could not read, and reads again`() async throws {
        let agents = try AgentsDay.agents()
        let calls = Counter()
        let reading: @Sendable (Date) async -> AgentsReading? = { moment in
            calls.add()
            return calls.value == 1 ? nil : agents.reading(at: moment)
        }
        let feed = AgentsDay.feed(reading)
        feed.setShown(true)
        await feed.settle()
        #expect(feed.page == .unavailable(.notRead))
        feed.refresh()
        await feed.settle()
        #expect(try AgentsDay.list(feed.page).agents.count == 3)
        let whole = try NowStage.sample()
        let look = NowLastLook.controlled()
        let stage = NowStage(look: look, source: {
            NowFeed.Source(
                AgentsSource(browsers: .sampleDay) { _ in nil }, activity: whole.activity, sinceLook: whole.sinceLook,
                context: whole.context
            )
        })
        await stage.show()
        #expect(stage.feed.page.content == .unavailable("Sight couldn't read today's connections."))
        stage.feed.setShown(false)
        #expect(look.moment == nil)
    }
}

// MARK: - None found in the person's account

extension WhoRunsNotKnownTests {
    /// What a day can lack of its connections.
    enum Lack: CaseIterable {
        /// Some of what is stored of it could not be read.
        case unreadable
        /// Its connections were read an hour less far than its processes.
        case behind
        /// Its past connections cannot be shown.
        case closed

        @MainActor func taken(from day: GivenDay) -> GivenDay {
            switch self {
            case .unreadable: day.with { $0.hasUnreadable = true }
            case .behind: day.read(through: Watermark(
                    connections: .known(AgentsDay.at(9, 0)), processes: .known(AgentsDay.now), now: AgentsDay.now
                ))
            case .closed: day.closed(.clearing)
            }
        }

        @MainActor var line: String {
            switch self {
            case .unreadable: DayToldPagesTests.unreadable
            case .behind: AgentsReadThroughTests.through("09:00")
            case .closed: WhoRunsNotKnownTests.clearing
            }
        }
    }

    /// "No agents found in your account." claims as much as "No agents found." does. So where the day lacks something,
    /// the list says what, as Glance and the Now page do.
    @Test(arguments: Lack.allCases)
    func `that none was found in the person's account never stands without what the day lacks`(
        lack: Lack
    ) async throws {
        let day = lack.taken(from: Self.nobody().knowing(inOtherAccounts: 1))
        #expect(await AgentsDay.page(day.reading) == .unavailable(AgentsUnavailable(
            title: "No agents found in your account.", detail: Self.elsewhere, note: lack.line
        )))
        let glance = try await GlanceDay.list(GlanceDay.read(day).actors)
        #expect(glance.rows.isEmpty && glance.notice == "\(Self.elsewhere) \(lack.line)")
        let stage = await Self.now(day)
        #expect(try stage.day().actors.rows.isEmpty && stage.day().notice == "\(Self.elsewhere) \(lack.line)")
        stage.feed.close()
    }
}
