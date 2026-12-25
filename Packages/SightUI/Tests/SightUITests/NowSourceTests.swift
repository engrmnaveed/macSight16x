// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// What the sources of the Now page must never do (docs/engineering/views.md §16.4): the rules `AgentsSourceTests`
/// holds for the Agents list and those `GlanceActorsSourceTests` holds for Glance's agents, since the same names are
/// drawn here, and this page's own. A scan holds the spellings its rules list, one code line at a time, and
/// review holds the rest.
struct NowSourceTests {
    /// The previews and their samples: made-up words and sizes for a debug build.
    static let samples: Set = ["NowPreviews.swift", "NowSamples.swift"]

    /// What would keep the moment a person last looked beyond the value it came in: a setting, a file, the state the
    /// system restores or hands to another device, or a variable that the whole process shares.
    static let keeping = [
        "UserDefaults", "AppStorage", "SceneStorage", "CFPreferences", "NSUbiquitousKeyValueStore", "FileManager",
        "FileHandle", "OutputStream", "fopen(", "write(to:", "NSKeyedArchiver", "userActivity", "NSUserActivity",
        "Pasteboard", "NotificationCenter", "nonisolated(unsafe)",
    ]

    /// What would write it to a log.
    static let logging = [
        "SightLog", "Logger", "print(", "Print(", "NSLog", "os_log", "dump(", "Signposter", "standardError",
        "standardOutput",
    ]

    /// What would read the clock, or hold what it read: the page is given the time, and holds nothing.
    static let holding = #"\bDate\(|\bDate\.(now|init)\b|SinceNow|\bstatic var\b|\b(class|actor) [A-Z]"#

    static let own: [AgentsSourceTests.Rule] = [
        AgentsSourceTests.Rule(
            name: "when a person looks is neither kept nor logged",
            breaks: { line in
                (keeping + logging).contains { line.contains($0) } || AgentsSourceTests.matches(line, holding)
            },
            fires: [
                "@AppStorage(\"lastLook\") var look = 0.0", "UserDefaults.standard.set(look, forKey: \"look\")",
                "FileManager.default.createFile(atPath: path, contents: data)", "try data.write(to: file)",
                "FileHandle.standardError.write(data)", ".userActivity(\"look\") { $0.title = look }",
                "static var lastLook: Date?", "nonisolated(unsafe) static let look = Box()", "final class Look {",
                "SightLog.app.info(\"\\(lastLook)\")", "print(look)", "debugPrint(look)", "NSLog(\"%@\", look)",
                "os_log(\"looked\")", "dump(look)", "let now = Date()", "Date.now", "Date.init()",
                "Date(timeIntervalSinceNow: 0)", "let now: Date = .init(timeIntervalSinceNow: 0)",
            ],
            quiet: [
                "public init?(_ timeline: ActivityTimeline, lastLook: Date?, calendar: Calendar) {",
                "static let headingGap = SightSpacing.space2", "private let window: DateInterval",
                "NowActorsCard(list: day.actors, openAgents: actions.openAgents)",
                "ActivityActorMark(actor: .other, symbol: ActivityActorMark.Symbol.gap)",
            ]
        ),
        AgentsSourceTests.Rule(
            name: "every text is given as it is, or drawn from words that know their names",
            breaks: { line in
                AgentsSourceTests.matches(line, #"\bText\((?!verbatim: |[a-z.]+\.drawn\(|line\.text\))"#)
            },
            fires: [
                "Text(.init(status.sentence))", "Text(status.sentence)", "Text(AttributedString(detail))", "Text(",
            ],
            quiet: [
                "Text(verbatim: status.sentence)", "Text(row.name.drawn(.body))", "Text(line.text)",
                "NowText.workingNow",
            ]
        ),
        AgentsSourceTests.Rule(
            name: "nothing but a control takes the keyboard's focus",
            breaks: { line in
                ["focusable(", "FocusState", ".focused(", "focusSection", "defaultFocus"].contains { line.contains($0) }
            },
            fires: [".focusable()", ".focusable(true)", "@FocusState private var focus: Int?"],
            quiet: ["Button(action: open) {", ".contentShape(Rectangle())"]
        ),
        AgentsSourceTests.Rule(
            name: "a line opens nothing and is not heard to, whatever Activity's does",
            breaks: { line in
                AgentsSourceTests.matches(line, #"ActivitySpoken\.line|Disclosure|isOpen|[Ee]xpanded|[Cc]ollapsed"#)
            },
            fires: [
                ".spoken(ActivitySpoken.line(line, now: now, formatter: formatter))", "DisclosureGroup {",
                "if isOpen {", "value: AgentsText.collapsed",
            ],
            quiet: [
                ".spoken(NowSpoken.line(line, now: now, formatter: formatter))",
                ".spoken(ActivitySpoken.gap(gap, now: now, formatter: formatter))",
                "NowLinesView(lines: lines, openActivity: actions.openActivity)",
            ]
        ),
        AgentsSourceTests.Rule(
            name: "no word of mode, scope or what is allowed, which are for later versions",
            breaks: { line in
                AgentsSourceTests.matches(line, #"\b(scope|Scope|mode|Mode|allowed|Allowed|blocked|Blocked)\b"#)
            },
            fires: ["Text(verbatim: NowText.mode)", "localized: \"In scope\","],
            quiet: ["NowText.workingNow", "bundle: .module,"]
        ),
    ]

    static let rules = own + GlanceActorsSourceTests.rules + AgentsSourceTests.rules

    static func sources() throws -> [(name: String, text: String)] {
        let folder = GlanceWiringSourceTests.folder.appending(path: "Now")
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path()).filter { $0.hasSuffix(".swift") }
        return try names.sorted().filter { !samples.contains($0) }.map { name in
            try (name, String(contentsOf: folder.appending(path: name), encoding: .utf8))
        }
    }

    @Test func `the folder is read`() throws {
        #expect(try Self.sources().map(\.name) == [
            "NowActions.swift", "NowActorList.swift", "NowActorRow.swift", "NowActorsCard.swift",
            "NowActorsHeading.swift", "NowLayout.swift", "NowLines.swift", "NowLinesView.swift", "NowPage.swift",
            "NowRegion.swift", "NowSectionView.swift", "NowSpoken.swift", "NowStatusView.swift", "NowText.swift",
            "NowTitleLine.swift", "NowVitalsView.swift",
        ])
    }

    @Test(arguments: own.map(\.name))
    func `each rule fires on its fixtures and stays quiet on the others`(name: String) throws {
        let rule = try #require(Self.own.first { $0.name == name })
        for line in rule.fires {
            #expect(rule.breaks(line), "\(name) must fire on: \(line)")
        }
        for line in rule.quiet {
            #expect(!rule.breaks(line), "\(name) must stay quiet on: \(line)")
        }
    }

    @Test func `no source line breaks a rule`() throws {
        for (name, text) in try Self.sources() {
            for line in AgentsSourceTests.code(text) {
                for rule in Self.rules where !Self.isExempt(name, from: rule) {
                    #expect(!rule.breaks(Self.helped(line)), "\(name): \(rule.name): \(line)")
                }
            }
        }
    }

    /// The sizes that are not tokens stand in the one file made for them.
    private static func isExempt(_ name: String, from rule: AgentsSourceTests.Rule) -> Bool {
        name == "NowLayout.swift" && rule.name.hasPrefix("no number as a")
    }

    /// The help tags' words are `NowSpoken.help`'s here, where the Agents list has its own, and a vital's are its own.
    private static func helped(_ line: String) -> String {
        line.replacingOccurrences(of: "NowSpoken.help(", with: "AgentsSpoken.help(")
            .replacingOccurrences(of: ".helpTag(tile.help(", with: ".helpTag(AgentsSpoken.help(")
    }

    /// Only the name and the project are held to one line, and a vital's label, which is a fixed word.
    @Test func `only a name is cut`() throws {
        var cut: [String] = []
        for (name, text) in try Self.sources() {
            let code = AgentsSourceTests.code(text)
            #expect(!code.contains { $0.contains("minimumScaleFactor(") }, "\(name)")
            for line in code where line.contains("lineLimit(") {
                cut.append("\(name): \(line.trimmingCharacters(in: .whitespaces))")
            }
        }
        #expect(cut == [
            "NowActorsCard.swift: .lineLimit(1)", "NowActorsCard.swift: .lineLimit(1)",
            "NowVitalsView.swift: .lineLimit(1)",
        ])
    }

    @Test func `every source starts with its license line`() throws {
        for (name, text) in try Self.sources() {
            #expect(text.hasPrefix("// SPDX-License-Identifier: Apache-2.0\n"), "\(name)")
        }
    }
}
