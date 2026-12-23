// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// What the Agents views must never do, read from their sources (views.md §14.4; rules 2 and 9 of M2-12's plan, §4):
/// search a sentence's text for a name, read it as a localized key or as Markdown, or set a size, a space, a radius
/// or a color that is not a token. Each rule is one line long, with fixtures that must fire and fixtures that must
/// stay quiet, so a rule that stops firing fails here (the lead's ruling G11). A scan holds the spellings its rules
/// list, one code line at a time (comments are not read), not every way to break the rule; review holds the rest.
struct AgentsSourceTests {
    /// A rule over one line of code, the files it does not apply to, and fixtures of each kind.
    struct Rule: Sendable {
        let name: String
        let breaks: @Sendable (String) -> Bool
        let fires: [String]
        let quiet: [String]
        var exempt: Set<String> = []
    }

    /// Whether a line matches a pattern.
    static func matches(_ line: String, _ pattern: String) -> Bool {
        guard let expression = try? NSRegularExpression(pattern: pattern) else {
            return false
        }
        return expression.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil
    }

    /// A number written in a line, which is not part of a name.
    static let number = #"(?<![A-Za-z0-9_.])[1-9][0-9]*(\.[0-9]+)?(?![A-Za-z0-9_])"#

    static let searches = [
        "range(of:", "ranges(of:", "firstRange(", "firstMatch(", "wholeMatch(", "prefixMatch(", "Regex",
        "NSRegularExpression", "LocalizedStringKey", "markdown", "Markdown(", ".spoken.contains(",
        ".text.contains(", "characters.contains(", "spoken.firstIndex(", "text.firstIndex(", ".contains(where:",
        "localizedStandardContains",
    ]

    static let sizing = [".frame(", ".padding(", ".offset(", "spacing:", "cornerRadius:", "lineWidth:", ".system(size:"]

    static let layoutFiles: Set = [
        "AgentsLayout.swift", "AgentsSamples.swift", "SessionLayout.swift", "SessionSamples.swift",
    ]

    static let colors = "red|blue|green|orange|yellow|purple|pink|gray|grey|black|white|primary|secondary"
        + "|accentColor|mint|teal|cyan|indigo|brown"

    static let styleShorthand = #"\.(background|foregroundStyle|foregroundColor|tint|fill|stroke|border)"#
        + #"\(\s*\.("# + colors + #")\b"#

    static let rules: [Rule] = [
        Rule(
            name: "no search of a sentence, and no reading of it as a key or as Markdown",
            breaks: { line in searches.contains { line.contains($0) } },
            fires: [
                "let at = text.range(of: name)",
                "Text(LocalizedStringKey(reading))",
                "if words.text.contains(name)",
            ],
            quiet: ["Text(verbatim: reading)", "let range = 0 ..< count", "names.contains(name)"]
        ),
        Rule(
            name: "no color named by Color.<name>",
            breaks: { matches($0, #"\bColor\.(?!clear\b)[a-z]\w*"#) },
            fires: [".fill(Color.red)", "let tint = Color.accentColor"],
            quiet: ["Color.clear.frame(maxWidth: .infinity)", ".fill(SightColor.surface3)", "return .clear"]
        ),
        Rule(
            name: "no color made from numbers or from the system",
            breaks: { matches($0, #"\bColor\((red|white|hue|\.sRGB|\.display|"|nsColor|uiColor)|NSColor|UIColor"#) },
            fires: ["Color(red: 0.1, green: 0.2, blue: 0.3)", "Color(white: 0.5)", "NSColor.labelColor"],
            quiet: ["SightColor.ink", "ColorToken.surface0", "colorSchemeContrast"]
        ),
        Rule(
            name: "no color shorthand for a style",
            breaks: { matches($0, styleShorthand) },
            fires: [
                ".background(.red)",
                ".foregroundStyle(.red)",
                ".tint(.blue)",
                ".fill(.white)",
                ".foregroundColor(.gray)",
            ],
            quiet: [
                ".background(SightColor.surface2, in: shape)",
                ".foregroundStyle(SightColor.ink)",
                ".fill(SightColor.line)",
                ".background(.clear)",
                ".tint(SightColor.accent)",
            ]
        ),
        Rule(
            name: "no number in a frame's flexible sizes",
            breaks: { matches($0, #"\b(minWidth|maxWidth|idealWidth|minHeight|maxHeight|idealHeight):\s*[1-9]"#) },
            fires: ["minWidth: 120,", "idealHeight: 44", ".frame(maxWidth: 300)", "maxHeight: 28"],
            quiet: [
                "minHeight: SightSize.sizeRow2",
                "maxWidth: .infinity,",
                "idealWidth: AgentsLayout.titleWidth",
                "minWidth: 0",
            ]
        ),
        Rule(
            name: "no number as a width or a height",
            breaks: { matches($0, #"\b(width|height):\s*[1-9]"#) },
            fires: [".frame(width: 28, height: 28)", "height: 20", "width: 4.5"],
            quiet: [
                ".frame(width: side, height: side)",
                "width: AgentsLayout.clearButton",
                "height: SightSize.sizeHit",
            ],
            exempt: layoutFiles
        ),
        Rule(
            name: "no localized string from anything but a literal",
            breaks: { matches($0, #"\blocalized:\s*[^"\s]"#) },
            fires: ["localized: name,", "String(localized: reading, bundle: .module)", "localized: key"],
            quiet: [
                "localized: \"Pause\",",
                "String(localized: \"Show all \\(count)\", bundle: .module)",
                "localized: \"\\(count) event\",",
            ]
        ),
        Rule(
            name: "no number in a spacer's minimum length",
            breaks: { matches($0, #"Spacer\(minLength:\s*[1-9]"#) },
            fires: ["Spacer(minLength: 8)", "Spacer(minLength: 12.5)"],
            quiet: ["Spacer(minLength: 0)", "Spacer()", "Spacer(minLength: SightSpacing.space2)"]
        ),
        Rule(
            name: "no custom font",
            breaks: { $0.contains(".font(.custom(") },
            fires: [".font(.custom(\"Menlo\", size: 12))"],
            quiet: [".font(.system(size: AgentsLayout.smallGlyph))", ".font(TypeStyle.caption.font)"]
        ),
        Rule(
            name: "no opacity: a state is drawn in its token, not faded",
            breaks: { $0.contains(".opacity(") },
            fires: [".opacity(0.45)", ".opacity(isEnabled ? 1 : 0.3)", "content.opacity(level)"],
            quiet: ["let opacity = 1", "SightColor.surface3", "Color.clear"]
        ),
        Rule(
            name: "no foregroundColor",
            breaks: { $0.contains("foregroundColor(") },
            fires: [".foregroundColor(SightColor.ink)", ".foregroundColor(.primary)", "text.foregroundColor(color)"],
            quiet: [".foregroundStyle(SightColor.ink)", "let foreground = SightColor.ink2"]
        ),
        Rule(
            name: "no number as a shadow's radius",
            breaks: { matches($0, #"\.shadow\((color:[^,]+,\s*)?radius:\s*[1-9]"#) },
            fires: [".shadow(radius: 4)", ".shadow(color: SightColor.line, radius: 2, y: 1)", ".shadow(radius: 8.5)"],
            quiet: [".shadow(radius: 0)", ".shadow(radius: AgentsLayout.shadow)", "let shadowRadius = 4"]
        ),
        Rule(
            name: "no number as a line spacing",
            breaks: { matches($0, #"\.lineSpacing\(\s*[1-9]"#) },
            fires: [".lineSpacing(4)", ".lineSpacing(1.5)", "text.lineSpacing( 2)"],
            quiet: [".lineSpacing(0)", ".lineSpacing(SightSpacing.space1)", "let lineSpacing = 4"]
        ),
        Rule(
            name: "no help tag but through Text(verbatim:), so observed text is no format and no key",
            breaks: { line in
                let modifier = line.replacingOccurrences(of: "AgentsSpoken.help(", with: "")
                return modifier.contains(".help(") && !modifier.contains(".help(Text(verbatim:")
            },
            fires: [
                ".help(name)",
                ".help(\"Pause\")",
                ".help(LocalizedStringKey(text))",
                ".help(Text(text))",
                ".help(AgentsSpoken.help(row))",
            ],
            quiet: [
                ".help(Text(verbatim: AgentsSpoken.help(row)))",
                "element.help(Text(verbatim: help))",
                "help: AgentsSpoken.help(row)",
                "let help = 1",
            ]
        ),
        Rule(
            name: "no number as a padding",
            breaks: { matches($0, #"\.padding\((\.[a-z]+,\s*)?"# + number) },
            fires: [".padding(12)", ".padding(.horizontal, 12)", ".padding(.top, 8)", ".padding(.leading, 4.5)"],
            quiet: [
                ".padding(.horizontal, SightSpacing.space2)",
                ".padding(WindowLayout.contentInsets)",
                ".padding(.top, 0)",
                ".padding(AgentsLayout.labelPadding)",
            ]
        ),
        Rule(
            name: "no number as a size, a space or a radius",
            breaks: { line in sizing.contains { line.contains($0) } && matches(line, number) },
            fires: [
                ".frame(width: 20)",
                ".offset(x: 4, y: 4)",
                "VStack(spacing: 8) {",
                "RoundedRectangle(cornerRadius: 4)",
                "shape.strokeBorder(color, lineWidth: 2)",
                ".font(.system(size: 12))",
            ],
            quiet: [
                "VStack(alignment: .leading, spacing: SightSpacing.space2) {",
                ".frame(maxWidth: .infinity, alignment: .leading)",
                ".offset(x: side * AgentsLayout.badgeOverhang, y: side * AgentsLayout.badgeOverhang)",
                "VStack(alignment: .leading, spacing: 0) {",
                ".font(.system(size: AgentsLayout.chevron, weight: .semibold))",
            ],
            exempt: layoutFiles
        ),
        Rule(
            name: "no try!, no fatalError, no @unchecked, no key or image from a literal",
            breaks: { line in
                ["try!", "fatalError(", "@unchecked", "Text(\"", "Image(\""].contains { line.contains($0) }
            },
            fires: [
                "let value = try! decode()",
                "fatalError(\"no\")",
                "struct Box: @unchecked Sendable {",
                "Text(\"Pause\")",
            ],
            quiet: ["Text(verbatim: AgentsText.pause)", "Image(systemName: symbol)", "let value = try? decode()"]
        ),
    ]

    @Test func `the folder is read`() throws {
        let names = try Self.sources().map(\.name)
        for name in [
            "AgentWords.swift", "AgentRow.swift", "AgentsPage.swift", "AgentsList.swift", "AgentsCrowd.swift",
            "AgentTile.swift", "AgentRowView.swift", "AgentsListView.swift", "AgentsOthersCard.swift",
            "AgentsCrowdView.swift", "AgentsStateViews.swift", "AgentsSectionView.swift", "AgentsLayout.swift",
        ] {
            #expect(names.contains(name), "\(name)")
        }
    }

    /// A rule that does not fire on what it is for, or that fires on what it is not, is no rule.
    @Test(arguments: rules.map(\.name))
    func `each rule fires on its fixtures and stays quiet on the others`(name: String) throws {
        let rule = try #require(Self.rules.first { $0.name == name })
        #expect(!rule.fires.isEmpty && !rule.quiet.isEmpty, "\(name) has fixtures of both kinds")
        for line in rule.fires {
            #expect(rule.breaks(line), "\(name) must fire on: \(line)")
        }
        for line in rule.quiet {
            #expect(!rule.breaks(line), "\(name) must stay quiet on: \(line)")
        }
    }

    @Test func `no source line breaks a rule`() throws {
        for (name, text) in try Self.sources() {
            for line in Self.code(text) {
                for rule in Self.rules where !rule.exempt.contains(name) {
                    #expect(!rule.breaks(line), "\(name): \(rule.name): \(line)")
                }
            }
        }
    }

    @Test func `a comment is not read as code`() {
        let lines = Self.code("/// Color.red and .padding(12) are said here\n    // try! range(of:\nlet value = 1")
        #expect(lines == ["let value = 1"])
    }

    @Test func `every source starts with its license line`() throws {
        for (name, text) in try Self.sources() {
            #expect(text.hasPrefix("// SPDX-License-Identifier: Apache-2.0\n"), "\(name)")
        }
    }
}

extension AgentsSourceTests {
    /// The Agents folder of `SightUI`'s sources.
    static let folder = URL(filePath: #filePath)
        .deletingLastPathComponent() // SightUITests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // SightUI
        .appending(path: "Sources/SightUI/Agents")

    static func sources() throws -> [(name: String, text: String)] {
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path()).filter { $0.hasSuffix(".swift") }
        return try names.sorted().map { try ($0, String(contentsOf: folder.appending(path: $0), encoding: .utf8)) }
    }

    /// The code lines of a source: those that are not a comment.
    static func code(_ text: String) -> [String] {
        text.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
    }
}
