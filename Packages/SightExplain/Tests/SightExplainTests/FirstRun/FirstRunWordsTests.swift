// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightExplain
import Testing

/// What the first run says (M1-16, M6-15): the frames' words where they are true of 1.0, every limit that spike S7
/// found, and nothing of what 1.0 does not do.
struct FirstRunWordsTests {
    /// Every text of a screen, what VoiceOver alone reads included.
    static func texts(_ screen: FirstRunScreen) -> [String] {
        let words = FirstRunWords(screen)
        return [words.title] + words.paragraphs + [words.list?.heading].compactMap(\.self) + (words.list?.lines ?? [])
            + words.meterRows + words.notes + [words.back].compactMap(\.self) + [words.forward, words.step]
    }

    /// Every text of the first run.
    static let all = FirstRunScreen.allCases.flatMap(texts)
        + [true, false].map(FirstRunWords.moveToApplications)
        + [FirstRunWords.windowTitle, FirstRunWords.meterLabel]

    // MARK: Screen by screen

    @Test func `the first screen says what Sight shows, and where its record is`() {
        #expect(Self.texts(.welcome) == [
            "See what your Mac is doing, and who's doing it.",
            "Sight shows your Mac's vitals, and where your apps and agents connect.",
            "Free and open source. Nothing Sight sees leaves this Mac.",
            "Sight keeps a record of what it sees on this Mac. You can delete it in Settings, under Privacy and data.",
            "Start",
            "Step 1 of 4",
        ])
    }

    @Test func `the second says that the vitals work already`() {
        #expect(Self.texts(.vitals) == [
            "Vitals are live.",
            "This already works. No permission needed.",
            "Click the meter in the menu bar to open it.",
            "Back",
            "Continue",
            "Step 2 of 4",
        ])
    }

    @Test func `the third says how Sight looks, and what it doesn't show`() {
        #expect(Self.texts(.connections) == [
            "See where your apps and agents connect.",
            """
            Every few seconds, Sight looks at the programs you run and the addresses they're connected to. It only \
            looks: it can't stop a connection.
            """,
            "What it doesn't show",
            "The names behind the addresses.",
            "How much each app sends or receives.",
            "Every program and connection: one that comes and goes between two looks can be missed.",
            "What runs under other accounts, the system's own included.",
            "Which permissions your apps have.",
            "Back",
            "Continue",
            "Step 3 of 4",
        ])
    }

    @Test func `the last says where Sight is, and names the meter's rows`() {
        #expect(Self.texts(.menuBar) == [
            "Sight lives here.",
            "Click the meter in the menu bar any time to see who is doing what.",
            "CPU",
            "Memory",
            "Network",
            "Your agents",
            "Back",
            "Done",
            "Step 4 of 4",
        ])
    }

    @Test func `the window and the meter's rows have a name for VoiceOver`() {
        #expect(FirstRunWords.windowTitle == "Welcome to 16x Sight")
        #expect(FirstRunWords.meterLabel == "The meter's rows, from the top")
    }

    @Test func `from a disk image only a copy that asks for updates promises them`() {
        #expect(FirstRunWords.moveToApplications(getsUpdates: true)
            == "Move Sight to Applications first. Then it can open at login and get updates.")
        #expect(FirstRunWords.moveToApplications(getsUpdates: false)
            == "Move Sight to Applications first. Then it can open at login.")
    }

    // MARK: Against the documents

    /// The words of D1, D2 and D6 that 1.0 keeps, each held to its screen's row in copy guide §9.
    @Test(arguments: [
        ("D1 Welcome", FirstRunScreen.welcome, [
            "See what your Mac is doing, and who's doing it.",
            "Free and open source. Nothing Sight sees leaves this Mac.",
            "Start",
        ]),
        ("D2 Vitals are live", .vitals, [
            "Vitals are live.",
            "This already works. No permission needed.",
            "Click the meter in the menu bar to open it.",
            "Back",
            "Continue",
        ]),
        ("D6 Done", .menuBar, [
            "Sight lives here.",
            "Click the meter in the menu bar any time to see who is doing what.",
            "Back",
            "Done",
        ]),
    ])
    func `the frames' words are the copy guide's`(name: String, screen: FirstRunScreen, kept: [String]) throws {
        let row = try #require(Self.lines(of: "docs/design/copy-guide.md").first { $0.hasPrefix("| \(name) |") })
        for words in kept {
            #expect(row.contains(words), "the guide's row lacks: \(words)")
            #expect(Self.texts(screen).contains(words), "the screen lacks: \(words)")
        }
    }

    /// Each line of spike S7 §1's "It cannot show", by how it begins, and the words that say it here.
    static let limits: [(spike: String, here: String)] = [
        ("Process start and exit as they happen", "Every program and connection: one that comes and goes"),
        ("Connections of root and system-account processes", "What runs under other accounts, the system's own"),
        ("The host name a program asked for", "The names behind the addresses."),
        ("Bytes sent or received per connection or per process", "How much each app sends or receives."),
        ("Connections that open and close between two looks", "one that comes and goes between two looks"),
        ("Which permissions any app has been granted", "Which permissions your apps have."),
        ("Anything at all to stop, hold or pause a connection", "It only looks: it can't stop a connection."),
    ]

    @Test func `the third screen says every limit the spike found`() throws {
        let lines = try Self.lines(of: "docs/engineering/spikes/S7-no-entitlement.md")
        let heading = try #require(lines.firstIndex(of: "| It can show | It cannot show |"), "S7 §1 has no such table")
        // After the heading and the rule under it, up to the table's end.
        let rows = lines[(heading + 2)...].prefix { $0.hasPrefix("|") }
        let cannot = rows.map { row in
            row.split(separator: "|", omittingEmptySubsequences: false)[2].trimmingCharacters(in: .whitespaces)
        }
        #expect(cannot.count == Self.limits.count, "the spike's table has other lines now")
        let said = Self.texts(.connections).joined(separator: "\n")
        for limit in Self.limits {
            #expect(cannot.contains { $0.hasPrefix(limit.spike) }, "the spike lacks: \(limit.spike)")
            #expect(said.contains(limit.here), "the screen lacks: \(limit.here)")
        }
    }

    // MARK: What it never says

    /// Words of what 1.0 does not have: control, learning, a permission to give, other versions. And three that say
    /// more of an agent than a look at its connections can (M6-12).
    static let never = [
        "allow", "block", "protect", "held", "hold", "pause", "scope", "learn", "turn on", "approve", "secure",
        "version", "soon", "later", "coming", "will ", "talking", "working", "idle", "dial", "bots", "service",
        "changes shape", "everything",
    ]

    @Test func `it never speaks of what 1.0 does not do`() {
        for text in Self.all {
            for word in Self.never {
                #expect(!text.localizedCaseInsensitiveContains(word), "“\(word)” in: \(text)")
            }
        }
    }

    @Test func `it speaks of permissions only to say that none is needed, and that none is shown`() {
        #expect(Self.all.filter { $0.localizedCaseInsensitiveContains("permission") } == [
            "This already works. No permission needed.",
            "Which permissions your apps have.",
        ])
    }

    @Test func `amounts and names are spoken of only as not shown`() {
        let listed = FirstRunWords(.connections).list?.lines ?? []
        let words = ["sends", "receives", "how much", "names", "sites"]
        for text in Self.all where words.contains(where: text.localizedCaseInsensitiveContains) {
            #expect(listed.contains(text), "said outside the list: \(text)")
        }
    }

    // MARK: Reading the documents

    private static func lines(of path: String) throws -> [String] {
        try #require(String(validating: Repository.bytes(path), as: UTF8.self), "not read: \(path)")
            .components(separatedBy: "\n")
    }
}
