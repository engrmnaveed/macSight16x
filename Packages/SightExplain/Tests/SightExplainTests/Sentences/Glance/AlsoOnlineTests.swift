// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The line under Glance's agents that says what else is online, and the short list it opens to (A3, F1).
struct AlsoOnlineTests {
    /// The day of these programs, each with a connection open now but those of `closed`.
    static func today(
        _ open: [Subject],
        closed: [Subject] = [],
        coverage: ConnectionCoverage = Flow.exact,
        at moment: Double = 100
    ) throws -> ActorsToday {
        let service = try Places.service("svc-a")
        // Of another account's connection only the address is ever known.
        let address = try LedgerWords.address(1)
        let inputs = try open.map { subject in
            try Record(subject, subject.account == .another ? address : service).with { $0.coverage = coverage }
                .open(at: 100).input
        } + closed.map { try Flow.ended($0, service, from: 0, to: 50) }
        return ActorsToday(inputs + [Marks.watermark(100)], dayStart: Clock.start, at: Clock.at(moment))
    }

    static func online(
        _ today: ActorsToday,
        followsRows: Bool = true,
        isOffline: Bool = false
    ) -> AlsoOnline? {
        AlsoOnline(today, followsRows: followsRows, isOffline: isOffline, context: AgentsWords.context)
    }

    static func apps(_ count: Int) throws -> [Subject] {
        try (0 ..< count).map { try Subjects.observed("app-\($0)") }
    }

    // MARK: The line

    @Test(arguments: [
        (5, true, true, "5 apps and macOS are also online."), (1, true, true, "1 app and macOS are also online."),
        (5, false, true, "5 apps are also online."), (1, false, true, "1 app is also online."),
        (0, true, true, "macOS is also online."), (0, false, true, nil),
        (5, true, false, "5 apps and macOS are online."), (1, true, false, "1 app and macOS are online."),
        (5, false, false, "5 apps are online."), (1, false, false, "1 app is online."),
        (0, true, false, "macOS is online."), (0, false, false, nil),
        (1200, false, true, "1,200 apps are also online."),
    ])
    func `it counts the apps with a connection open now, and names macOS`(
        apps: Int, macOS: Bool, followsRows: Bool, words: String?
    ) throws {
        let system = try macOS ? [Subjects.system()] : []
        let idle = try [Subjects.observed("app-idle")] + (macOS ? [] : [Subjects.system()])
        let today = try Self.today(Self.apps(apps) + system, closed: idle)
        #expect(Self.online(today, followsRows: followsRows)?.line.text == words)
    }

    @Test func `the frames' lines and the guide's are these`() throws {
        let cells = try CopyGuide.table(after: "**State sheets.**").filter { $0.first == "Glance (F1)" }
            .compactMap(\.last)
        let many = try #require(Self.online(Self.today(Self.apps(38) + [Subjects.system()]))).line.text
        #expect(try Frames.draws(many, in: "F1-Glance-states.dc.html"))
        #expect(cells.contains { $0.hasSuffix(" · \(many)") })
        let system = try #require(Self.online(Self.today([Subjects.system()]))).line.text
        #expect(try Frames.draws(system, in: "F1-Glance-states.dc.html"))
        #expect(cells.contains { $0.hasSuffix(" · \(system)") })
        let five = try #require(Self.online(Self.today(Self.apps(5) + [Subjects.system()]))).line.text
        #expect(try Frames.draws(five, in: "A3-Glance-calm.dc.html"))
    }

    /// Agents and bots have rows, or are in the line for the rest of them.
    @Test func `agents and bots are not counted`() throws {
        let today = try Self.today([Subjects.registered("Claude Code"), Subjects.bot("bot-a")] + Self.apps(2))
        #expect(Self.online(today)?.line.text == "2 apps are also online.")
        #expect(try Self.online(Self.today([Subjects.registered("Claude Code")])) == nil)
    }

    /// It is an app that may be more, and Glance has no row that says so.
    @Test func `a possible agent is counted among the apps, and named by its program`() throws {
        let today = try Self.today(Self.apps(1) + [Agents.possible("aider")])
        let online = try #require(Self.online(today))
        #expect(online.line.text == "2 apps are also online.")
        #expect(online.programs.map(\.name.text) == ["app-0", "aider"])
        #expect(online.programs.allSatisfy { $0.detail == nil })
    }

    /// Sight says "macOS" only of what it read as macOS's from the process table as it stands (`Subject.actorPhrase`).
    @Test func `what only looks like part of macOS is one of the apps, and may be more`() throws {
        let online = try #require(Self.online(Self.today([Subjects.system(strength: .remembered)])))
        #expect(online.line.text == "At least 1 app is also online.")
        #expect(online.programs.map(\.name.text) == ["Software that looks like part of macOS"])
        #expect(online.programs.map(\.kind) == [.program], "and has no mark of macOS's")
    }

    // MARK: What is not known

    @Test func `with no figure to be sure of it says at least, by the Agents list's own rule`() throws {
        let sampled = Record.coverage(existence: .sampled)
        let looked = try Self.today(Self.apps(5) + [Subjects.system()], coverage: sampled)
        #expect(Self.online(looked)?.line.text == "At least 5 apps and macOS are also online.")
        #expect(try Self.online(Self.today(Self.apps(1), coverage: sampled))?.line.text
            == "At least 1 app is also online.")
        // One Sight knows nothing about may be several.
        let notKnown = try Self.today(Self.apps(1) + [Subjects.notKnown()])
        #expect(Self.online(notKnown)?.line.text == "At least 2 apps are also online.")
        // With no app online, "at least 0" says nothing.
        let none = try Self.today([Subjects.system()], closed: [Subjects.notKnown()])
        #expect(Self.online(none)?.line.text == "macOS is also online.")
    }

    /// The Apps row lists a possible agent in a row of its own, so only with one do the two counts differ.
    @Test func `with no possible agent its count is the Apps row's`() throws {
        for (open, closed) in try [
            (Self.apps(3), Self.apps(2)), (Self.apps(3) + [Subjects.notKnown()], []),
            (Self.apps(2), [Subjects.notKnown()]), ([Actors.otherAccount()] + Self.apps(1), []),
        ] {
            let today = try Self.today(open, closed: closed)
            let row = try #require(today.appsSummary?.onlineNow.said)
            let number = Formats.formatter.count(row.number)
            let words = "\(row.isWhole ? "" : "At least ")\(number) apps are also online."
            #expect(Self.online(today)?.line.text == words)
        }
    }

    @Test func `nobody is said to be online while the Mac is offline, or the connections are read less far`() throws {
        let subjects = try Self.apps(5) + [Subjects.system()]
        #expect(try Self.online(Self.today(subjects), isOffline: true) == nil)
        #expect(try Self.online(Self.today(subjects, at: 220)) != nil)
        #expect(try Self.online(Self.today(subjects, at: 221)) == nil)
        let open = try subjects.map { try Record($0, Places.service("svc-a")).open(at: 100).input }
        #expect(Self.online(ActorsToday(open, dayStart: Clock.start, at: Clock.start)) == nil, "never read")
    }

    // MARK: The list it opens to

    @Test func `it names the apps online in the Agents list's order, then another account's programs`() throws {
        let other = try Actors.otherAccount()
        let quiet = try Subjects.observed("app-quiet")
        let place = try Places.service("svc-a")
        let inputs = try [("app-small", 10), ("app-large", 900)].map { name, sent in
            try Record(Subjects.observed(name), place).with { $0.bytes = Record.carrying(UInt64(sent), 0) }
                .open(at: 100).input
        }
        let rest = try [Record(other, LedgerWords.address(1)), Record(Subjects.system(), place)]
            .map { try $0.open(at: 100).input }
        let today = try ActorsToday(
            rest + inputs + [Flow.ended(quiet, place, from: 0, to: 1), Marks.watermark(100)],
            dayStart: Clock.start,
            at: Clock.at(100)
        )
        let online = try #require(Self.online(today))
        #expect(online.line.text == "3 apps and macOS are also online.")
        #expect(online.programs.map(\.name.text) == ["app-large", "app-small", "program-x"])
        #expect(online.programs.map { $0.detail?.text } == [nil, nil, "Another account on this Mac"])
        #expect(online.programs.map(\.kind) == [.app, .app, .program])
        #expect(online.more == nil)
        #expect(try Self.online(Self.today([Subjects.system()]))?.programs.isEmpty == true, "the line has named it")
    }

    /// They are counted as every app is, and the line is the one it was.
    @Test func `the apps with an agent inside come first, with the mark, and the line counts them as apps`() throws {
        let (cursor, mail) = try (Inside.registered("Cursor"), Subjects.observed("Mail"))
        let agent = try Subjects.registered("Claude Code")
        let subjects = try Self.apps(AlsoOnline.most) + [cursor, mail, agent, Subjects.system()]
        let marked = try #require(Self.online(Inside.today(subjects, [Inside.session(agent, in: mail)])))
        #expect(marked.programs.prefix(3).map(\.name.text) == ["Cursor", "Mail", "app-0"])
        #expect(marked.programs.map(\.hasAgentInside) == [true, true] + Array(repeating: false, count: 38))
        #expect(marked.programs.allSatisfy { $0.kind == .app })
        #expect(marked.line.text == "42 apps and macOS are also online." && marked.more?.text == "2 more.")
        // One that made no connection is not in the list, though an agent runs in it.
        let without = try Inside.today([mail, agent], [Inside.session(agent, in: cursor)])
        #expect(Self.online(without)?.programs.map(\.hasAgentInside) == [false])
    }

    @Test func `a long list is cut, and says how many more there are`() throws {
        let most = AlsoOnline.most
        let whole = try #require(Self.online(Self.today(Self.apps(most))))
        #expect(whole.programs.count == most && whole.more == nil)
        let long = try #require(Self.online(Self.today(Self.apps(most + 12))))
        #expect(long.programs.count == most)
        #expect(long.more?.text == "12 more.")
        #expect(long.line.text == "\(most + 12) apps are also online.")
    }

    @Test func `it prints nothing of what it holds`() throws {
        let online = try #require(Self.online(Self.today(Self.apps(1))))
        #expect(String(describing: online) == AlsoOnline.placeholder && Mirror(reflecting: online).children.isEmpty)
        let program = try #require(online.programs.first)
        #expect(String(describing: program) == AlsoOnline.Program.placeholder)
        #expect(Mirror(reflecting: program).children.isEmpty)
    }
}
