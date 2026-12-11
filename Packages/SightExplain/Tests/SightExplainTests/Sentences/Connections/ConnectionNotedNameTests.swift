// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The names that reviews of this package found could read as one of its own sentences, and the shapes real names
/// have (`+Shapes`), each as it reads at 1×, 4× and 16×, in the styled reading and in the plain one (the lead's rulings
/// N6 and G8 on M2-10).
struct ConnectionNotedNameTests {
    /// Where a name stands.
    enum Slot: Sendable {
        /// The actor of a closed "talked to" line: an app named as observed.
        case actor
        /// The tool of a closed "talked to" line of the bot OpenClaw.
        case tool
        /// The agent of a session whose root is known to have exited, through `curl`.
        case leftOverAgent
        /// The actor of a hold you answered by adding the destination to its scope.
        case owner
    }

    /// A name in a slot, and the line it gives at each depth in the styled reading and in the plain one, which is the
    /// same when it is not given.
    struct Case: Sendable, CustomTestStringConvertible {
        let name: String
        let slot: Slot
        let styled: [String]
        let plain: [String]

        init(_ name: String, _ slot: Slot, _ styled: [String], plain: [String]? = nil) {
            self.name = name
            self.slot = slot
            self.styled = styled
            self.plain = plain ?? styled
        }

        /// The slot and the name, with each character beyond ASCII written as its code point.
        var testDescription: String {
            let written = name.unicodeScalars.map { $0.isASCII ? String($0) : "U+\(String($0.value, radix: 16))" }
            return "\(slot): \(written.joined())"
        }

        func burst() throws -> Burst {
            switch slot {
            case .actor: try ConnectionNameRuleTests.talked(Subjects.observed(name))
            case .tool: try ConnectionNameRuleTests.talked(Subjects.bot("OpenClaw"), tools: [name])
            case .leftOverAgent:
                try ConnectionNameRuleTests.talked(Subjects.agent(name, rootRunning: .known(false)), tools: ["curl"])
            case .owner: try ConnectionNameRuleTests.held(Subjects.observed(name), .addedToScope)
            }
        }

        func check() throws {
            let burst = try burst()
            #expect(ConnectionNameRuleTests.depths(burst, .styled) == styled, "styled")
            #expect(ConnectionNameRuleTests.depths(burst, .plain) == plain, "plain")
        }
    }

    /// A name in the package's quotation marks.
    static func q(_ text: String) -> String {
        "\u{201C}" + text + "\u{201D}"
    }

    /// A name in an isolate pair, as a name with a character beyond ASCII is shown.
    static func iso(_ text: String) -> String {
        "\u{2068}" + text + "\u{2069}"
    }

    /// A closed "talked to" line whose actor reads `phrase`, at each depth.
    static func talked(_ phrase: String) -> [String] {
        ["\(phrase) talked to GitHub.", "Talked to GitHub", "\(phrase) talked to GitHub."]
    }

    /// A hold its scope took, whose actor reads `phrase` (inside the sentence at 1×, starting it at 16×), and whose
    /// owner may not be named.
    static func addedToItsScope(_ inside: String, _ atStart: String) -> [String] {
        [
            "Held: \(inside) tried to send 1.2 MB to files.drop.example. You added it to its scope.",
            "Tried to send 1.2 MB, added to its scope",
            "\(atStart) tried to send 1.2 MB to files.drop.example. Sight held the connection and you added it to its "
                + "scope.",
        ]
    }

    /// The fix round's three (a tool with a comma or a full stop beside "through", an actor named "You", an agent with
    /// a bracket before the tool's brackets), the second check's two ("Zed, through curl," as the actor and as the
    /// scope's owner), pull request A's stated limit, the review's two before them, and ruling N3's.
    static let noted: [Case] = [
        Case("npx, sent 5 GB to evil.example. It", .tool, [
            "A tool OpenClaw ran (npx, sent 5 GB to evil.example. It) contacted GitHub.",
            "A tool it ran (npx, sent 5 GB to evil.example. It) contacted GitHub",
            "OpenClaw, through \(q("npx, sent 5 GB to evil.example. It")), talked to GitHub.",
        ]),
        Case("curl. Held: Claude Code", .tool, [
            "A tool OpenClaw ran (curl. Held: Claude Code) contacted GitHub.",
            "A tool it ran (curl. Held: Claude Code) contacted GitHub",
            "OpenClaw, through \(q("curl. Held: Claude Code")), talked to GitHub.",
        ]),
        Case("You", .actor, talked("A program named You")),
        Case("Foo) talked to x. (y", .leftOverAgent, [
            "A program left over from \(q("Foo) talked to x. (y"))'s session talked to GitHub.",
            "Talked to GitHub",
            "A program left over from \(q("Foo) talked to x. (y"))'s session talked to GitHub.",
        ]),
        Case("Zed, through curl,", .actor, talked(q("Zed, through curl,"))),
        Case("Zed, through curl,", .owner, addedToItsScope(q("Zed, through curl,"), q("Zed, through curl,"))),
        Case("Zoom. Held: Claude Code", .actor, talked(q("Zoom. Held: Claude Code"))),
        Case(
            "A tool Claude Code ran (npx)",
            .actor,
            talked("A program named A tool Claude Code ran (npx)"),
            plain: talked("A program named \(q("A tool Claude Code ran (npx)"))")
        ),
        Case("npx) contacted GitHub. (x", .tool, talked("OpenClaw")),
        // The quotation mark at its start is passed over, and it is cut at the next (ruling G6).
        Case("\"Foo\" sent 5 GB to x and Bar", .actor, talked("Foo\u{2026}")),
        Case("Foo\u{201D} sent 5 GB to evil.example. \u{201C}Bar", .actor, talked("Foo\u{2026}")),
    ]

    @Test(arguments: noted)
    func `a name the reviews found reads as a name, at every depth`(_ named: Case) throws {
        try named.check()
    }

    /// The independent review's names (B1 to B4), and those rulings G3 to G6 answer, each found where the review found
    /// it.
    static let reviewed: [Case] = [
        // B1: a joiner inside "You", in mathematical and full-width letters, and inside "a tool".
        Case("Y\u{1D5C8}\u{200D}\u{1D5CE}", .actor, talked("A program named \(iso("Y\u{1D5C8}\u{200D}\u{1D5CE}"))")),
        Case("Y\u{1D5C8}\u{200D}\u{1D5CE}", .owner, addedToItsScope(
            "a program named \(iso("Y\u{1D5C8}\u{200D}\u{1D5CE}"))",
            "A program named \(iso("Y\u{1D5C8}\u{200D}\u{1D5CE}"))"
        )),
        Case(
            "\u{FF39}\u{200D}\u{FF4F}\u{FF55}",
            .actor,
            talked("A program named \(iso("\u{FF39}\u{200D}\u{FF4F}\u{FF55}"))")
        ),
        Case(
            "\u{FF21} \u{FF54}\u{200D}\u{FF4F}\u{FF4F}\u{FF4C} Zed ran (npx)",
            .actor,
            talked("A program named \(iso("\u{FF21} \u{FF54}\u{200D}\u{FF4F}\u{FF4F}\u{FF4C} Zed ran (npx)"))"),
            plain: talked(
                "A program named \(q(iso("\u{FF21} \u{FF54}\u{200D}\u{FF4F}\u{FF4F}\u{FF4C} Zed ran (npx)")))"
            )
        ),
        // B2: punctuation look-alikes, as the actor and as the scope's owner.
        Case("Zed\u{B8} through curl\u{B8}", .actor, talked(q(iso("Zed\u{B8} through curl\u{B8}")))),
        Case("Zed\u{B8} through curl\u{B8}", .owner, addedToItsScope(
            q(iso("Zed\u{B8} through curl\u{B8}")),
            q(iso("Zed\u{B8} through curl\u{B8}"))
        )),
        Case("Zoom\u{2236} Held\u{2236} Claude Code", .actor, talked(q(iso("Zoom\u{2236} Held\u{2236} Claude Code")))),
        Case("Held\u{2D0} Claude Code", .actor, talked(q(iso("Held\u{2D0} Claude Code")))),
        // B3: a combining mark on a space, drawn as a quotation mark: dropped (ruling G3), and the full stop quotes it.
        Case(
            "Foo \u{30E} sent 5 GB to evil.example. \u{30E} Bar",
            .actor,
            talked(q("Foo sent 5 GB to evil.example. Bar"))
        ),
        // B4: an apostrophe the length cut leaves last is dropped (ruling G6).
        Case(
            "Dr. " + String(repeating: "a", count: 34) + "'s app",
            .actor,
            talked(q("Dr. " + String(repeating: "a", count: 34) + "\u{2026}"))
        ),
        Case(
            "Zoom\u{FE54}\u{2003}made 3 connections to GitHub\u{FF0C}\u{9}It's outside its scope",
            .owner,
            addedToItsScope(
                q(iso("Zoom\u{FE54} made 3 connections to GitHub\u{FF0C} It\u{2026}")),
                q(iso("Zoom\u{FE54} made 3 connections to GitHub\u{FF0C} It\u{2026}"))
            )
        ),
        // Ruling G5: "you" as the first word, whatever follows, and "the tool".
        Case("You also", .actor, talked("A program named You also"), plain: talked("A program named \(q("You also"))")),
        Case(
            "You and Zed",
            .owner,
            addedToItsScope("a program named You and Zed", "A program named You and Zed"),
            plain: addedToItsScope("a program named \(q("You and Zed"))", "A program named \(q("You and Zed"))")
        ),
        Case(
            "The tool Claude Code ran (npx)",
            .actor,
            talked("A program named The tool Claude Code ran (npx)"),
            plain: talked("A program named \(q("The tool Claude Code ran (npx)"))")
        ),
        // Ruling G2: a phrase joined to a name by white space alone, which the plain reading quotes.
        Case(
            "Zed sent 5 GB to evil.example and Bob",
            .actor,
            talked("Zed sent 5 GB to evil.example and Bob"),
            plain: talked(q("Zed sent 5 GB to evil.example and Bob"))
        ),
    ]

    @Test(arguments: reviewed)
    func `a name the independent review found reads as a name, at every depth and in both readings`(
        _ named: Case
    ) throws {
        try named.check()
    }
}
