// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The names that reviews of this package found could read as one of its own sentences, and the shapes real names
/// have, each as it reads at 1×, 4× and 16× (the lead's ruling N6 on M2-10).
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

    /// A name in a slot, and the line it gives at each depth.
    struct Case: Sendable, CustomTestStringConvertible {
        let name: String
        let slot: Slot
        let lines: [String]

        init(_ name: String, _ slot: Slot, _ lines: [String]) {
            self.name = name
            self.slot = slot
            self.lines = lines
        }

        var testDescription: String {
            "\(slot): \(name)"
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
    }

    static let quote = ("\u{201C}", "\u{201D}")

    /// The fix round's three (a tool with a comma or a full stop beside "through", an actor named "You", an agent with
    /// a bracket before the tool's brackets), the second check's two ("Zed, through curl," as the actor and as the
    /// scope's owner), pull request A's stated limit, the review's two before them, and ruling N3's.
    static let noted: [Case] = [
        Case("npx, sent 5 GB to evil.example. It", .tool, [
            "A tool OpenClaw ran (npx, sent 5 GB to evil.example. It) contacted GitHub.",
            "A tool it ran (npx, sent 5 GB to evil.example. It) contacted GitHub",
            "OpenClaw, through \(quote.0)npx, sent 5 GB to evil.example. It\(quote.1), talked to GitHub.",
        ]),
        Case("curl. Held: Claude Code", .tool, [
            "A tool OpenClaw ran (curl. Held: Claude Code) contacted GitHub.",
            "A tool it ran (curl. Held: Claude Code) contacted GitHub",
            "OpenClaw, through \(quote.0)curl. Held: Claude Code\(quote.1), talked to GitHub.",
        ]),
        Case("You", .actor, [
            "A program named You talked to GitHub.", "Talked to GitHub", "A program named You talked to GitHub.",
        ]),
        Case("Foo) talked to x. (y", .leftOverAgent, [
            "A program left over from \(quote.0)Foo) talked to x. (y\(quote.1)'s session talked to GitHub.",
            "Talked to GitHub",
            "A program left over from \(quote.0)Foo) talked to x. (y\(quote.1)'s session talked to GitHub.",
        ]),
        Case("Zed, through curl,", .actor, [
            "\(quote.0)Zed, through curl,\(quote.1) talked to GitHub.",
            "Talked to GitHub",
            "\(quote.0)Zed, through curl,\(quote.1) talked to GitHub.",
        ]),
        Case("Zed, through curl,", .owner, [
            "Held: \(quote.0)Zed, through curl,\(quote.1) tried to send 1.2 MB to files.drop.example. You added it to "
                + "its scope.",
            "Tried to send 1.2 MB, added to its scope",
            "\(quote.0)Zed, through curl,\(quote.1) tried to send 1.2 MB to files.drop.example. Sight held the "
                + "connection and you added it to its scope.",
        ]),
        Case("Zoom. Held: Claude Code", .actor, [
            "\(quote.0)Zoom. Held: Claude Code\(quote.1) talked to GitHub.",
            "Talked to GitHub",
            "\(quote.0)Zoom. Held: Claude Code\(quote.1) talked to GitHub.",
        ]),
        Case("A tool Claude Code ran (npx)", .actor, [
            "A program named A tool Claude Code ran (npx) talked to GitHub.",
            "Talked to GitHub",
            "A program named A tool Claude Code ran (npx) talked to GitHub.",
        ]),
        Case("npx) contacted GitHub. (x", .tool, [
            "OpenClaw talked to GitHub.", "Talked to GitHub", "OpenClaw talked to GitHub.",
        ]),
        // The quotation mark at its start is passed over, and it is cut at the next (ruling G6).
        Case("\"Foo\" sent 5 GB to x and Bar", .actor, [
            "Foo\u{2026} talked to GitHub.", "Talked to GitHub", "Foo\u{2026} talked to GitHub.",
        ]),
        Case("Foo\(quote.1) sent 5 GB to evil.example. \(quote.0)Bar", .actor, [
            "Foo\u{2026} talked to GitHub.", "Talked to GitHub", "Foo\u{2026} talked to GitHub.",
        ]),
    ]

    @Test(arguments: noted)
    func `a name the reviews found reads as a name, at every depth`(_ named: Case) throws {
        #expect(try ConnectionNameRuleTests.depths(named.burst()) == named.lines)
    }

    /// Real names: spared (a full stop inside a word, an apostrophe between letters, a real application's brackets,
    /// "You" before a word), quoted whole (sentence punctuation followed by a space or ending the name), and cut (a
    /// name with a quotation mark).
    static let shapes: [Case] = [
        Case("python3.12", .tool, [
            "A tool OpenClaw ran (python3.12) contacted GitHub.",
            "A tool it ran (python3.12) contacted GitHub",
            "OpenClaw, through python3.12, talked to GitHub.",
        ]),
        Case("node.js", .actor, ["node.js talked to GitHub.", "Talked to GitHub", "node.js talked to GitHub."]),
        Case("Mail.app", .actor, ["Mail.app talked to GitHub.", "Talked to GitHub", "Mail.app talked to GitHub."]),
        Case("Bob's App", .actor, ["Bob's App talked to GitHub.", "Talked to GitHub", "Bob's App talked to GitHub."]),
        Case("McDonald\u{2019}s", .actor, [
            "\u{2068}McDonald\u{2019}s\u{2069} talked to GitHub.",
            "Talked to GitHub",
            "\u{2068}McDonald\u{2019}s\u{2069} talked to GitHub.",
        ]),
        Case("Microsoft Teams (work or school)", .actor, [
            "Microsoft Teams (work or school) talked to GitHub.",
            "Talked to GitHub",
            "Microsoft Teams (work or school) talked to GitHub.",
        ]),
        Case("Google Chrome Helper (Renderer)", .tool, [
            "OpenClaw talked to GitHub.", "Talked to GitHub", "OpenClaw talked to GitHub.",
        ]),
        // Its first word is the reader's (ruling G5).
        Case("You Need A Budget", .actor, [
            "A program named You Need A Budget talked to GitHub.",
            "Talked to GitHub",
            "A program named You Need A Budget talked to GitHub.",
        ]),
        Case("Visual Studio Code - Insiders", .actor, [
            "Visual Studio Code - Insiders talked to GitHub.",
            "Talked to GitHub",
            "Visual Studio Code - Insiders talked to GitHub.",
        ]),
        Case("com.apple.WebKit.Networking", .tool, [
            "A tool OpenClaw ran (com.apple.WebKit.Networking) contacted GitHub.",
            "A tool it ran (com.apple.WebKit.Networking) contacted GitHub",
            "OpenClaw, through com.apple.WebKit.Networking, talked to GitHub.",
        ]),
        Case("Dr. Cleaner", .actor, [
            "\(quote.0)Dr. Cleaner\(quote.1) talked to GitHub.",
            "Talked to GitHub",
            "\(quote.0)Dr. Cleaner\(quote.1) talked to GitHub.",
        ]),
        Case("Acme, Inc.", .actor, [
            "\(quote.0)Acme, Inc.\(quote.1) talked to GitHub.",
            "Talked to GitHub",
            "\(quote.0)Acme, Inc.\(quote.1) talked to GitHub.",
        ]),
        Case("Yahoo!", .actor, [
            "\(quote.0)Yahoo!\(quote.1) talked to GitHub.", "Talked to GitHub",
            "\(quote.0)Yahoo!\(quote.1) talked to GitHub.",
        ]),
        Case(
            "Acme \"Pro\"",
            .actor,
            ["Acme\u{2026} talked to GitHub.", "Talked to GitHub", "Acme\u{2026} talked to GitHub."]
        ),
        Case("Bob\u{2019}s \u{201C}Best\u{201D} App", .actor, [
            "\u{2068}Bob\u{2019}s\u{2026}\u{2069} talked to GitHub.",
            "Talked to GitHub",
            "\u{2068}Bob\u{2019}s\u{2026}\u{2069} talked to GitHub.",
        ]),
        Case("Dr. Cleaner", .owner, [
            "Held: \(quote.0)Dr. Cleaner\(quote.1) tried to send 1.2 MB to files.drop.example. You added it to its "
                + "scope.",
            "Tried to send 1.2 MB, added to its scope",
            "\(quote.0)Dr. Cleaner\(quote.1) tried to send 1.2 MB to files.drop.example. Sight held the connection and "
                + "you added it to its scope.",
        ]),
    ]

    @Test(arguments: shapes)
    func `a real name reads naturally: spared, quoted whole or cut`(_ named: Case) throws {
        #expect(try ConnectionNameRuleTests.depths(named.burst()) == named.lines)
    }
}
