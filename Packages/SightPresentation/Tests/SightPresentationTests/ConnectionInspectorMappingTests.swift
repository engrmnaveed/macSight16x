// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
@testable import SightExplain
import SightNet
@testable import SightPresentation
@testable import SightUI
import Testing

/// The connection inspector's content and the list's rows as the views take them (views.md §15.8), made of the sample
/// day's inspections as the app reads them: every word is `SightExplain`'s and none is changed, and what is decided in
/// the mapping, the type of each line and the mark beside it, follows from which fact it is and from its names.
@Suite(.hangCeiling)
@MainActor
struct ConnectionInspectorMappingTests {
    /// One connection of the sample day in both forms.
    private struct Mapped {
        let record: ConnectionActivity
        let content: InspectorContent
        let drawn: InspectedConnection
        let item: ConnectionListItem
    }

    /// Every connection of the sample day, a browser's among them, as it stood at a moment.
    private static func day(at moment: Date = ActivityDemoTests.scenario.now) throws -> [Mapped] {
        let activity = try ActivityDemoTests.activity()
        let inspections = DemoInspections(scenario: ActivityDemoTests.scenario, activity: activity)
        var last: [ConnectionID: ConnectionActivity] = [:]
        var order: [ConnectionID] = []
        for case let .connection(record) in activity.inputs(through: moment)
            where last.updateValue(record, forKey: record.id) == nil
        {
            order.append(record.id)
        }
        let watermark = Watermark(connections: .known(moment), processes: .known(moment), now: moment)
        let gaps = inspections.gaps(through: moment)
        return try order.map { id in
            let record = try #require(last[id])
            let inspection = try #require(try inspections.inspect(id, through: moment))
            let content = try #require(InspectorContent(
                inspection, gaps: gaps, at: watermark, context: ActivityDemoTests.context
            ))
            let identity = ConnectionListItem.Identity(id.rawValue)
            return Mapped(
                record: record,
                content: content,
                drawn: InspectedConnection(content, id: identity),
                item: ConnectionListItem(content, id: identity, firstSeen: record.firstSeen)
            )
        }
    }

    private static func hold(at moment: Date = ActivityDemoTests.scenario.now) throws -> Mapped {
        try #require(day(at: moment).first { $0.record.hold != nil }, "the day has no hold")
    }

    private static func words(_ text: ActivityCellText?) -> String? {
        text.map { String($0.text.characters) }
    }

    // MARK: The hold (B10)

    @Test func `the 09:40 hold is drawn as B10 has it, but for what demo mode does not know`() throws {
        let hold = try Self.hold()
        let path = hold.drawn.path
        #expect(path.mark == .agent && path.verdict == .stoppedByYou && path.verdictText == "Stopped by you")
        let nodes = [path.actor, path.process, path.host, path.address].map { node in
            [Self.words(node?.title), Self.words(node?.caption)]
        }
        #expect(nodes == [
            ["Claude Code", "acme-api"], ["curl", "PID 48213"], ["files.drop.example", "name"],
            ["203.0.113.77:443", "address and port"],
        ])
        #expect([path.actor, path.host, path.address].map(\.style) == [.caption, .dataSmall, .dataSmall])
        #expect(path.process?.style == .dataSmall)
        #expect(Self.words(hold.drawn.summary) == "Claude Code, through curl, tried to send 1.2 MB to "
            + "files.drop.example. Sight held the connection and you kept it stopped. Nothing was sent.")
        #expect([hold.drawn.who, hold.drawn.place, hold.drawn.amount].map(\.title) == ["Who", "Where", "How much"])
        #expect(hold.drawn.closing == "Sight shows who was talking and how much, never what was said.")

        let facts = Dictionary(uniqueKeysWithValues: hold.drawn.facts.map { ($0.id, $0) })
        #expect(facts[.actor]?.mark == .agent && facts[.category]?.mark == .unrecognized)
        #expect(facts.values.count { $0.mark != nil } == 2, "no other fact has a mark")
        #expect(facts[.pid]?.lines.map(\.style) == [.data] && facts[.process]?.lines.map(\.style) == [.body])
        #expect(facts[.process]?.lines.map(\.isKnown) == [false])
        #expect(facts[.pid]?.help == ActivityExplanation(
            name: "What is a PID?",
            text: "The number macOS gives a program while it runs. Another program can have the same number later."
        ))
        #expect(facts[.actor]?.help == nil && facts[.category]?.help == nil)
    }

    @Test func `while the hold waits the pane and the row say so`() throws {
        let hold = try Self.hold(at: ActivityDemoTests.Moment.holdWaits.time)
        #expect(hold.drawn.path.verdict == .held && hold.item.verdict == .held)
        #expect(hold.drawn.path.verdictText == hold.item.verdictText)
    }

    // MARK: Every connection of the day

    /// Each fact of the content is there once, in its order, with its label, its lines, their notes and whether each is
    /// known, word for word in both readings.
    @Test func `every word of the content is drawn, and none is changed`() throws {
        let day = try Self.day()
        #expect(day.count > 100, "the day has only \(day.count)")
        for one in day {
            let sections = [one.drawn.who, one.drawn.place, one.drawn.amount]
            for (section, drawn) in zip(InspectorFields.Section.allCases, sections) {
                let fields = one.content.fields[section]
                #expect(drawn.title == section.title)
                #expect(drawn.facts.map(\.label) == fields.map(\.label))
                #expect(drawn.facts.map(\.id) == fields.map { InspectedFact.Kind($0.id) })
                #expect(drawn.facts.map { $0.help?.name } == fields.map { $0.help?.question })
                #expect(drawn.facts.map { $0.help?.text } == fields.map { $0.help?.answer })
                let lines = zip(drawn.facts.flatMap(\.lines), fields.flatMap(\.lines))
                #expect(drawn.facts.flatMap(\.lines).count == fields.flatMap(\.lines).count)
                for (line, source) in lines {
                    #expect(Self.words(line.text) == source.text.reading(.styled).text)
                    #expect(line.text.spoken == source.text.reading(.plain).text)
                    #expect(Self.words(line.note) == source.note?.reading(.styled).text)
                    #expect(line.isKnown == source.isKnown)
                }
            }
            #expect(Self.words(one.drawn.summary) == one.content.summary.reading(.styled).text)
            #expect(one.drawn.id.rawValue == one.record.id.rawValue && one.item.id == one.drawn.id)
        }
    }

    /// A name's place is the reading's own, so the names are drawn apart in every text that has one.
    @Test func `a text with a name draws it in the name's weight`() throws {
        for one in try Self.day() {
            for (field, fact) in zip(one.content.fields.who + one.content.fields.place, one.drawn.facts) {
                for (source, line) in zip(field.lines, fact.lines) {
                    let named = line.text.text.runs.contains { $0.font != nil }
                    #expect(named == source.text.holdsName, "\(fact)")
                }
            }
        }
    }

    /// The row and the pane are of one content: the same far end, verdict and words.
    @Test func `a row says what its pane says`() throws {
        for one in try Self.day() {
            let path = one.drawn.path
            #expect(one.item.verdict == path.verdict && one.item.verdictText == path.verdictText)
            #expect(one.item.time == one.record.firstSeen)
            let end = path.host.isKnown ? path.host : path.address
            #expect(Self.words(one.item.remote) == Self.words(end.title))
            #expect(one.item.remote == end.title, "in the same type")
            switch one.record.destination.naming {
            case .thisMac: #expect(one.item.remoteContent == .words && Self.words(one.item.remote) == "This Mac")
            case .address: #expect(one.item.remoteContent == .address, "never a column of hidden names")
            case .host, .service: #expect(one.item.remoteContent == .host)
            case .notKept: #expect(one.item.remoteContent == .words && Self.words(one.item.remote) == "Not kept")
            }
        }
    }

    /// A browser's own connection (docs/decisions.md #98): its place reads "Not kept" in the path, in the facts and in
    /// the row, as words that state no fact, with no dashed circle; who made it and how much it carried are drawn.
    @Test func `a connection whose destination is not kept says so and is drawn whole`() throws {
        let browsers = try Self.day().filter { $0.record.destination.naming == .notKept }
        #expect(!browsers.isEmpty, "the day has none")
        for one in browsers {
            let path = one.drawn.path
            #expect([path.host, path.address].map { Self.words($0.title) } == ["Not kept", "Not kept"])
            #expect([path.host, path.address].allSatisfy { !$0.isKnown && $0.style == .caption })
            #expect(one.drawn.place.facts.map(\.id) == [.host, .addressAndPort, .firstSeen])
            for line in one.drawn.place.facts.flatMap(\.lines) {
                #expect(Self.words(line.text) == "Not kept" && line.note == nil && !line.isKnown && line.style == .body)
            }
            #expect(one.drawn.place.facts.allSatisfy { $0.mark == nil })
            #expect(path.mark == .other && Self.words(path.actor.title) == "Safari")
            #expect(!one.drawn.amount.facts.flatMap(\.lines).contains { !$0.isKnown })
        }
    }

    /// The chip is an agent's or a bot's alone, while its session's root runs (a program left over from a session is a
    /// program, §15.7), and the dashed circle a destination's that is not recognized.
    @Test func `a mark is beside the actor and the category alone, for what they are`() throws {
        var kinds: Set<ActivityLine.Actor> = []
        for one in try Self.day() {
            let marks = Dictionary(uniqueKeysWithValues: one.drawn.facts.map { ($0.id, $0.mark) })
            let subject = one.record.subject
            let expected: InspectedFact.Mark? = switch (subject.kind, subject.basis.sessionRootRunning) {
            case (.agent, .known(true)?): .agent
            case (.bot, .known(true)?): .bot
            default: nil
            }
            #expect(marks[.actor] == .some(expected))
            #expect((marks[.category] == .some(.unrecognized)) == one.content.isUnrecognized)
            #expect(marks.filter { $0.value != nil }.keys.allSatisfy { $0 == .actor || $0 == .category })
            let isAnothers = one.record.subject.account == .another
            #expect((one.drawn.path.mark == nil) == isAnothers, "only another account's actor has no mark in the path")
            if let mark = one.drawn.path.mark {
                kinds.insert(mark)
            }
        }
        #expect(kinds.isSuperset(of: [.agent, .bot, .other]), "the day has \(kinds.count) kinds")
    }

    // MARK: The sources

    /// A name's place, and what a line is, come with the content: no source of the mapping searches a text for them.
    @Test func `no source of the mapping searches a sentence's text`() throws {
        let folder = ActivitySourceScanTests.sources.appending(path: "Network")
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path()).filter { $0.hasSuffix(".swift") }
        #expect(names.contains("InspectedConnection+Content.swift"))
        #expect(names.contains("ConnectionListItem+Content.swift"))
        for name in names {
            let text = try String(contentsOf: folder.appending(path: name), encoding: .utf8)
            for line in text.split(separator: "\n") where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                for spelling in ActivitySourceScanTests.refused {
                    #expect(!line.contains(spelling), "\(name): \(line)")
                }
            }
        }
    }

    // MARK: Another account

    /// Another account's connection has its address and nothing that names its program, its host or its kind: no
    /// process node, no mark, no chip, and a row by its address (docs/decisions.md #62 a).
    @Test func `another account's connection stands by its address alone`() throws {
        let other = try #require(Self.day().first { $0.record.subject.account == .another }, "the day has none")
        let drawn = other.drawn
        #expect(drawn.path.mark == nil && drawn.path.process == nil)
        #expect(drawn.facts.allSatisfy { $0.mark == nil })
        #expect(drawn.facts.map(\.id) == [.actor, .host, .addressAndPort, .firstSeen, .sent, .received])
        #expect(Self.words(drawn.path.host.title) == "Name not shown" && !drawn.path.host.isKnown)
        #expect(other.item.remoteContent == .address && Self.words(other.item.remote) == "192.0.2.17:443")
        guard case let .observed(program) = other.record.subject.name else {
            Issue.record("the other account's program has no name of its own")
            return
        }
        let shown = [drawn.path.actor, drawn.path.host, drawn.path.address].map(\.title.spoken)
            + drawn.facts.flatMap(\.lines).flatMap { [$0.text.spoken, $0.note?.spoken ?? ""] }
            + [other.item.remote.spoken, drawn.summary.spoken]
        #expect(!shown.contains { $0.contains(program.untrusted) }, "its program is named")
    }
}
