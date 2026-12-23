// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import SightPolicy
import Testing

/// What the hold prompt says of who, what and where, for holds that are not the guide's sample
/// (`CopyGuideHoldTests` has that one).
struct HoldTextTests {
    static let known = HoldAmount.midFlow(alreadySent: 0, attempted: .known(1_200_000))
    static let notKnown = HoldAmount.midFlow(alreadySent: 0, attempted: .unknown(.notReported))

    // MARK: The sentence

    /// A hold of one flow by Claude Code, and the sentence it gives.
    struct Said: Sendable, CustomTestStringConvertible {
        let place: FlowDestination
        let amount: HoldAmount
        let testDescription: String

        init(_ place: FlowDestination, _ amount: HoldAmount, _ sentence: String) {
            self.place = place
            self.amount = amount
            testDescription = sentence
        }
    }

    static let sentences: [Said] = [
        // What this Mac opened.
        Said(HeldPlaces.drop, .atStart, "Claude Code tried to reach an address Sight doesn't recognize."),
        Said(HeldPlaces.drop, known, "Claude Code tried to send 1.2 MB to an address Sight doesn't recognize."),
        Said(HeldPlaces.drop, notKnown, "Claude Code tried to send data to an address Sight doesn't recognize."),
        // An amount of nothing reads as nothing tried, so it is not given.
        Said(
            HeldPlaces.drop, .midFlow(alreadySent: 0, attempted: .known(0)),
            "Claude Code tried to send data to an address Sight doesn't recognize."
        ),
        Said(HeldPlaces.service, known, "Claude Code tried to send 1.2 MB to Example Code Host."),
        Said(HeldPlaces.service, .atStart, "Claude Code tried to reach Example Code Host."),
        // Who serves a shared domain is known, and whose page it is, is not: it reads as its host.
        Said(HeldPlaces.shared, .atStart, "Claude Code tried to reach someone.pages.code-host.example."),
        Said(HeldPlaces.bareAddress, .atStart, "Claude Code tried to reach an address Sight doesn't recognize."),
        Said(HeldPlaces.thisMac(), .atStart, "Claude Code tried to reach a program on this Mac."),
        Said(HeldPlaces.nowhere, .atStart, "Claude Code tried to reach an address Sight can't see."),
        // What the other side opened: no word says that the actor reached out.
        Said(
            HeldPlaces.host("files.drop.example", .known(.inbound)), .atStart,
            "An address Sight doesn't recognize tried to connect to Claude Code."
        ),
        Said(
            HeldPlaces.host("api.code.example", .known(.inbound)), .atStart,
            "Example Code Host tried to connect to Claude Code."
        ),
        Said(
            HeldPlaces.thisMac(50001, .known(.inbound)), .atStart,
            "A program on this Mac tried to connect to Claude Code."
        ),
        Said(
            HeldPlaces.to(at: nil, .known(.inbound)), .atStart,
            "An address Sight can't see tried to connect to Claude Code."
        ),
        Said(
            HeldPlaces.host("files.drop.example", .known(.inbound)), known,
            "Claude Code had a connection with an address Sight doesn't recognize and tried to send 1.2 MB."
        ),
        // Nothing says which side opened it.
        Said(
            HeldPlaces.host("files.drop.example", .unknown(.notReported)), .atStart,
            "Claude Code had a connection with an address Sight doesn't recognize."
        ),
        Said(
            HeldPlaces.host("files.drop.example", .unknown(.notReported)), notKnown,
            "Claude Code had a connection with an address Sight doesn't recognize and tried to send data."
        ),
    ]

    @Test(arguments: sentences)
    func `the sentence says what is known and nothing more`(_ said: Said) throws {
        #expect(try HoldWords.text(.agent(), to: said.place, said.amount).sentence.text == said.testDescription)
    }

    @Test func `an amount past every file on earth is cut, not read as less than nothing`() throws {
        let text = try HoldWords.text(.agent(), .midFlow(alreadySent: 0, attempted: .known(.max)))
        #expect(!text.sentence.text.contains("-"))
    }

    // MARK: Who

    /// An actor, and how the prompt names it: the name, what it is of, the project and the words of a pause.
    struct Named {
        let who: HeldActor
        let name: String
        let kind: Subject.Kind
        let project: String?
        let pause: String?

        init(_ who: HeldActor, _ name: String, _ kind: Subject.Kind, project: String? = nil, pause: String? = nil) {
            self.who = who
            self.name = name
            self.kind = kind
            self.project = project
            self.pause = pause
        }
    }

    static func actors() throws -> [Named] {
        let pause = "Pause Claude Code"
        return try [
            Named(.agent(), "Claude Code", .agent, project: "acme-api", pause: pause),
            Named(
                .agent(rootRunning: .known(false)), "A program left over from Claude Code's session", .program,
                project: "acme-api", pause: pause
            ),
            Named(
                .agent(rootRunning: .unknown(.notReported)), "A program from Claude Code's session", .program,
                project: "acme-api", pause: pause
            ),
            Named(.agent(named: .unknown(.notReported)), "Claude Code", .agent, pause: pause),
            Named(.agent(named: .known(ObservedString("\u{200B}\n"))), "Claude Code", .agent, pause: pause),
            Named(.app(), "Zoom", .app, pause: "Pause Zoom"),
            // Nothing can pause what the policy cannot name.
            Named(.app(signed: false), "Zoom", .app),
            Named(.system(), "macOS", .system, pause: "Pause macOS"),
            Named(.system(.remembered), "A program that looks like part of macOS", .program),
            Named(.program(), "curl", .program),
            Named(.notKnown(), "A program Sight couldn't identify", .notKnown),
        ]
    }

    @Test func `each actor is named as it is, and only one the policy can name has a pause`() throws {
        for row in try Self.actors() {
            let text = try HoldWords.text(row.who, reason: .rule)
            #expect(text.who.name.text == row.name)
            #expect(text.who.kind == row.kind, "\(row.who)")
            #expect(text.who.project?.reading(.styled).text == row.project, "\(row.who)")
            #expect(text.pause?.text == row.pause, "\(row.who)")
        }
    }

    @Test func `the tool is named only when it is known and its name may stand there`() throws {
        var words = try HoldWords(.agent())
        words.hold(HeldPlaces.drop)
        #expect(try words.text(tool: .named(ObservedString("curl"))).who.tool?.text == "through curl")
        #expect(try words.text(tool: .subjectItself).who.tool == nil)
        #expect(try words.text(tool: .notKnown(.notReported)).who.tool == nil)
        #expect(try words.text(tool: .named(ObservedString("curl (Keep stopped)"))).who.tool == nil)
        #expect(
            try words.text(tool: .named(ObservedString("Codex"))).who.tool?.text == "through a program named Codex"
        )
    }

    // MARK: Where

    /// A place, and what its row says of it: the name, the service, and the caption beside no signal and beside a
    /// first contact of this Mac.
    struct Row: Sendable, CustomTestStringConvertible {
        let place: FlowDestination
        let name: String
        let kind: HoldText.PlaceKind
        let service: String?
        let caption: String?
        let whenNew: String?

        init(
            _ place: FlowDestination,
            _ name: String,
            _ kind: HoldText.PlaceKind,
            service: String? = nil,
            _ caption: String?,
            canBeNew: Bool = true
        ) {
            self.place = place
            self.name = name
            self.kind = kind
            self.service = service
            self.caption = caption
            let new = "No app on this Mac other than a browser has contacted it before."
            whenNew = canBeNew ? [caption, new].compactMap(\.self).joined(separator: " ") : caption
        }

        var testDescription: String {
            "\(name), \(caption ?? "no caption")"
        }
    }

    static let places: [Row] = [
        Row(HeldPlaces.drop, "files.drop.example", .host, "Not recognized."),
        Row(HeldPlaces.service, "api.code.example", .host, service: "Example Code Host", nil),
        Row(HeldPlaces.shared, "someone.pages.code-host.example", .host, "Sight can't tell whose it is."),
        Row(HeldPlaces.bareAddress, "203.0.113.9", .address, "It has no name, only an address."),
        Row(HeldPlaces.claimed, "203.0.113.9", .address, "It has no name Sight can confirm, only an address."),
        Row(HeldPlaces.thisMac(), "This Mac", .thisMac, "127.0.0.1:5432", canBeNew: false),
        // The far port of a connection this Mac did not open says nothing of what it reached.
        Row(HeldPlaces.thisMac(50001, .known(.inbound)), "This Mac", .thisMac, "127.0.0.1", canBeNew: false),
        Row(HeldPlaces.nowhere, "Not known", .notKnown, "Sight can't see where this goes.", canBeNew: false),
    ]

    @Test(arguments: places)
    func `the place is named as an answer reaches it, with what is known of it`(_ row: Row) throws {
        let plain = try HoldWords.text(.agent(), to: row.place).place
        #expect(plain.name.text == row.name)
        #expect(plain.kind == row.kind)
        #expect(plain.service?.text == row.service)
        #expect(plain.caption?.text == row.caption)
        let new = try DecisionSignal(.newForMac(historyComplete: true), points: 1)
        #expect(try HoldWords.text(.agent(), to: row.place, signals: [new]).place.caption?.text == row.whenNew)
    }

    @Test func `a first contact is not said where the history may leave some out`() throws {
        var words = try HoldWords(.agent())
        words.hold(HeldPlaces.drop)
        let facts = try words.facts()
        let decision = try DecisionFacts(
            verdict: .hold, reason: .scored, isConfirmed: true, outer: nil, actor: .agent, onNew: nil,
            history: .notWhole, signals: [DecisionSignal(.newForMac(historyComplete: false), points: 1)], hold: nil,
            canEnforce: .known(true)
        )
        let text = try HoldText(
            HoldPromptFacts(
                prompt: facts.prompt, subject: facts.subject, tool: facts.tool, project: facts.project,
                decision: decision
            ),
            compiler: HoldWords.compiler(), knowledgeBase: #require(HoldWords.base),
            context: CopyGuideTimelineTests.context
        )
        #expect(text.place.caption?.text == "Not recognized.")
    }

    /// A program can put any name it likes in its handshake. The prompt never shows it, so it cannot make the person
    /// read the wrong place (decision #51).
    @Test func `a name that only the program gave is nowhere in the prompt`() throws {
        let both = HeldPlaces.to([("claimed.example", .tlsClientHello), ("files.drop.example", .flow)])
        for place in [HeldPlaces.claimed, both] {
            let text = try HoldWords.text(.agent(), to: place, Self.known)
            #expect(!text.everySentence.contains { $0.text.contains("claimed.example") })
        }
    }

    // MARK: After an answer

    @Test func `each notice has words of its own`() {
        #expect(HoldNotice.allCases.map(\.sentence.text) == [
            "It had already stopped by itself. Nothing was allowed.",
            "It had already stopped by itself. Nothing was added.",
            "It had already stopped by itself. Nothing new is allowed for this session.",
            "It had already gone through by itself.",
            "It had already gone through by itself. Nothing was added.",
            "It had already gone through by itself. Nothing new is allowed for this session.",
            "Your Add to scope didn't count, but what it added may still apply. Sight keeps trying to undo it.",
            "Your Allow for this session didn't count, but what it allowed may still apply. "
                + "Sight keeps trying to undo it.",
            "Sight couldn't make that change, so it's still held. You can allow it once or keep it stopped.",
            "Sight couldn't make that change, so it's still held. You can keep it stopped.",
            "What this adds has changed, so nothing was added. Read it again.",
            "This keeps changing. You can keep it stopped, or allow it once it's still.",
            "This keeps changing. You can add it once it's still, or go back.",
            "This moved or was hidden. You can keep it stopped, or allow it in a second.",
            "This moved or was hidden. You can add it in a second, or go back.",
        ])
        #expect(HoldText.detailsLabel(open: true).text == "Hide details")
    }

    /// While an answer that lasts is on its way, its change is in force for a moment, and another connection can pass
    /// by it. So "Nothing was allowed." is said of an Allow once alone, which changes no policy.
    @Test func `nothing is said to have been allowed by no answer but an Allow once`() {
        let saying = HoldNotice.allCases.filter { $0.sentence.text.contains("Nothing was allowed") }
        #expect(saying == [.alreadyStopped])
    }

    /// A notice about a change that could not be undone can stand after a later answer that was taken, or on a hold
    /// that has had none. So it names its answer, by the words on the control, and none speaks of the last one.
    @Test func `a notice about a change names the answer that made it`() throws {
        let words = try HoldWords.text(.agent())
        let session = try #require(words.choices.first { $0.choice == .allowForSession })
        let step = try #require(words.scopeStep)
        #expect(HoldNotice.sessionNotUndone.sentence.text.hasPrefix("Your \(session.label.text) didn't count"))
        #expect(HoldNotice.scopeNotUndone.sentence.text.hasPrefix("Your \(step.confirm.text) didn't count"))
        #expect(!HoldNotice.allCases.contains { $0.sentence.text.contains("last answer") })
    }

    @Test func `printing gives placeholders and no name`() throws {
        var words = try HoldWords(.agent())
        words.hold(HeldPlaces.drop)
        let facts = try words.facts(tool: .named(ObservedString("curl")))
        var dumped = ""
        dump(facts, to: &dumped)
        try dump(words.text(tool: .named(ObservedString("curl"))), to: &dumped)
        try dumped.append("\(facts) \(words.text())")
        for name in ["curl", "drop.example", "Claude", "acme"] {
            #expect(!dumped.contains(name), "\(name)")
        }
    }
}
