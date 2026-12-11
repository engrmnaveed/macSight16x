// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
import SightNet
import Testing

extension ConnectionNotedNameTests {
    /// Real name shapes: spared (a full stop inside a word, an apostrophe between letters, a real application's
    /// brackets), quoted whole (punctuation followed by a space or ending the name), and cut (a name with a quotation
    /// mark), in both readings: the plain one quotes every name of more than one word (ruling G2).
    static let shapes: [Case] = [
        Case("python3.12", .tool, [
            "A tool OpenClaw ran (python3.12) contacted GitHub.",
            "A tool it ran (python3.12) contacted GitHub",
            "OpenClaw, through python3.12, talked to GitHub.",
        ]),
        Case("node.js", .actor, talked("node.js")),
        Case("Mail.app", .actor, talked("Mail.app")),
        Case("Bob's App", .actor, talked("Bob's App"), plain: talked(q("Bob's App"))),
        Case("McDonald\u{2019}s", .actor, talked(iso("McDonald\u{2019}s"))),
        Case(
            "Microsoft Teams (work or school)",
            .actor,
            talked("Microsoft Teams (work or school)"),
            plain: talked(q("Microsoft Teams (work or school)"))
        ),
        Case("Google Chrome Helper (Renderer)", .tool, talked("OpenClaw")),
        Case(
            "Visual Studio Code - Insiders",
            .actor,
            talked("Visual Studio Code - Insiders"),
            plain: talked(q("Visual Studio Code - Insiders"))
        ),
        Case("com.apple.WebKit.Networking", .tool, [
            "A tool OpenClaw ran (com.apple.WebKit.Networking) contacted GitHub.",
            "A tool it ran (com.apple.WebKit.Networking) contacted GitHub",
            "OpenClaw, through com.apple.WebKit.Networking, talked to GitHub.",
        ]),
        Case("Dr. Cleaner", .actor, talked(q("Dr. Cleaner"))),
        Case("Acme, Inc.", .actor, talked(q("Acme, Inc."))),
        Case("Yahoo!", .actor, talked(q("Yahoo!"))),
        Case("Acme \"Pro\"", .actor, talked("Acme\u{2026}")),
        Case("Bob\u{2019}s \u{201C}Best\u{201D} App", .actor, talked(iso("Bob\u{2019}s\u{2026}"))),
        Case("Dr. Cleaner", .owner, addedToItsScope(q("Dr. Cleaner"), q("Dr. Cleaner"))),
        Case("Me & You", .actor, talked("Me & You"), plain: talked(q("Me & You"))),
        Case("C++ Builder", .actor, talked("C++ Builder"), plain: talked(q("C++ Builder"))),
        Case("YouTube", .actor, talked("YouTube")),
        Case("The Toolbox", .actor, talked("The Toolbox"), plain: talked(q("The Toolbox"))),
    ]

    @Test(arguments: shapes)
    func `a real name reads naturally: spared, quoted whole or cut`(_ named: Case) throws {
        try named.check()
    }

    /// Real name shapes the rulings of the independent review's round change: the wider punctuation quotes more names
    /// (ruling G4: a symbol, a modifier letter that ends a word, another script's full stop); the reader's word as a
    /// first word marks more (G5); an apostrophe between a digit and a letter no longer cuts, marks at the start are
    /// passed over (G6), and no double mark is spared, even inside a word (G10, a stated limit).
    static let shapesNowRead: [Case] = [
        // G4: quoted in both readings.
        Case("100% Pure", .actor, talked(q("100% Pure"))),
        Case("Yahoo! Mail", .actor, talked(q("Yahoo! Mail"))),
        Case("Who's Next?", .actor, talked(q("Who's Next?"))),
        Case("Acme Corp.", .actor, talked(q("Acme Corp."))),
        Case("\u{30B3}\u{30FC}\u{30D2}\u{30FC}", .actor, talked(q(iso("\u{30B3}\u{30FC}\u{30D2}\u{30FC}")))),
        Case(
            "\u{4E1C}\u{4EAC}\u{3002} \u{5927}\u{962A}",
            .actor,
            talked(q(iso("\u{4E1C}\u{4EAC}\u{3002} \u{5927}\u{962A}")))
        ),
        // G5: marked.
        Case(
            "You Need A Budget",
            .actor,
            talked("A program named You Need A Budget"),
            plain: talked("A program named \(q("You Need A Budget"))")
        ),
        Case("You.com", .actor, talked("A program named You.com")),
        Case("you-get", .tool, [
            "A tool OpenClaw ran (a program named you-get) contacted GitHub.",
            "A tool it ran (a program named you-get) contacted GitHub",
            "OpenClaw, through a program named you-get, talked to GitHub.",
        ]),
        // G10: a double mark inside a word is cut there, a Hebrew acronym's gershayim or U+0022 and a
        // transliteration's double prime among them.
        Case("\u{5E6}\u{5D4}\u{5F4}\u{5DC}", .actor, talked(iso("\u{5E6}\u{5D4}\u{2026}"))),
        Case("\u{5E6}\u{5D4}\"\u{5DC}", .actor, talked(iso("\u{5E6}\u{5D4}\u{2026}"))),
        Case("Ob\u{2BA}yedineniye", .actor, talked("Ob\u{2026}")),
        // G6: an apostrophe spared between a digit and a letter, marks passed over at the start, still cut elsewhere.
        Case("Hits of the 90's", .actor, talked("Hits of the 90's"), plain: talked(q("Hits of the 90's"))),
        Case(
            "\u{AB}\u{413}\u{43E}\u{441}\u{443}\u{441}\u{43B}\u{443}\u{433}\u{438}\u{BB}",
            .actor,
            talked(iso("\u{413}\u{43E}\u{441}\u{443}\u{441}\u{43B}\u{443}\u{433}\u{438}\u{2026}"))
        ),
        Case("\u{2019}Til Death", .actor, talked("Til Death\u{2026}"), plain: talked(q("Til Death\u{2026}"))),
        Case("Rock 'n' Roll", .actor, talked("Rock\u{2026}")),
        Case("Pandas' Helper", .actor, talked("Pandas\u{2026}")),
        Case("Monitor 27\u{2033}", .actor, talked("Monitor 27\u{2026}"), plain: talked(q("Monitor 27\u{2026}"))),
    ]

    @Test(arguments: shapesNowRead)
    func `a real name the round's rulings change reads as they say`(_ named: Case) throws {
        try named.check()
    }
}
