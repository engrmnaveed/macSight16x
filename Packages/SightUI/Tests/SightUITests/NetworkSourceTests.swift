// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// What the ledger's sources must never do, read from them (views.md §15.3; the plan's rules 1 and 7): search a host's,
/// an owner's or a name's text, read it as a localized key or as Markdown, or set a color or a size that is not a
/// token's or `NetworkLayout`'s. A scan holds the spellings it lists, not every way to break a rule; review holds the
/// rest. Each rule is a function of one line, and a fixture of lines shows that it fires, so a rule that stops matching
/// is seen by a test, not by a reviewer.
struct NetworkSourceTests {
    /// The Network folder of `SightUI`'s sources.
    static let folder = URL(filePath: #filePath)
        .deletingLastPathComponent() // SightUITests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // SightUI
        .appending(path: "Sources/SightUI/Network")

    /// The sources that draw or set a type, where a literal size or color would be a defect.
    static let drawing = [
        "NetworkCells.swift", "NetworkColumns.swift", "NetworkLedgerView.swift", "NetworkPageView.swift",
        "NetworkStateViews.swift", "NetworkStatus.swift", "NetworkLayout.swift", "NetworkProgramsView.swift",
        "NetworkProgramCells.swift", "NetworkSkeletonView.swift",
    ]

    /// The one source that makes fixed words, the only place a localized string is made.
    static let words = "NetworkText.swift"

    /// Every Swift source of the folder, by name.
    static func sources() throws -> [(name: String, text: String)] {
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path()).filter { $0.hasSuffix(".swift") }
        return try names.sorted().map { try ($0, String(contentsOf: folder.appending(path: $0), encoding: .utf8)) }
    }

    /// The lines of code, with comments left out.
    static func code(_ text: String) -> [String] {
        text.split(separator: "\n").map(String.init).filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
    }

    // MARK: The rules

    /// Spellings that search text, or read it as Markdown or a format.
    static let searching = ActivitySourceTests.refused + ["String(format:", "replacingOccurrences("]

    /// Where a localized string is made: only in `NetworkText.swift`, and only from a literal, so that nothing observed
    /// is read as a key. `localized:` opens a string made from a literal or from a value: a value would be a key.
    static func localization(_ line: String, file: String) -> [String] {
        // A bundle's `localizedString(forKey:)` reads its text as a key, whatever the file: refused everywhere.
        var found: [String] = []
        if line.contains("localizedString(forKey:") {
            found.append("reads text as a key: localizedString(forKey:")
        }
        for spelling in ["localized:", "LocalizationValue(", "LocalizedStringResource(", "NSLocalizedString("] {
            for piece in line.components(separatedBy: spelling).dropFirst() {
                let next = piece.drop { $0 == " " }.first
                if file != words {
                    found.append("localized outside NetworkText: \(spelling)")
                } else if next != "\"" {
                    found.append("localized from a value: \(spelling)")
                }
            }
        }
        return found
    }

    /// A number in a frame, a padding, a spacing, a radius, a line width, an offset or a font size, but 0.
    static func sizes(_ line: String) -> [String] {
        let keys = [
            "width: ", "height: ", "minWidth: ", "maxWidth: ", "idealWidth: ", "minHeight: ", "maxHeight: ",
            "idealHeight: ", "spacing: ", "size: ", "cornerRadius: ", "lineWidth: ", "offset(", "x: ", "y: ",
        ]
        var found = keys.filter { key in
            line.components(separatedBy: key).dropFirst().contains { isLiteral($0.first) }
        }
        for piece in line.components(separatedBy: "padding(").dropFirst() {
            // `padding(12)` and `padding(.horizontal, 12)`.
            let amount = piece.first == "." ? piece.components(separatedBy: ", ").dropFirst().first : piece
            if isLiteral(amount?.first) {
                found.append("padding(")
            }
        }
        return found.map { "a literal size after \($0)" }
    }

    /// A number but 0.
    private static func isLiteral(_ character: Character?) -> Bool {
        guard let character else { return false }
        return character.isNumber && character != "0"
    }

    /// A named, built or implicit color, where a token's is the only one to use (`.clear` is no color).
    static func colors(_ line: String) -> [String] {
        var found = ["Color(", ".init(red", "NSColor", "UIColor"].filter { line.contains($0) }
        // `Color.red`, but not `SightColor.ink` or `Color.clear`.
        for range in line.ranges(of: "Color.") {
            let before = range.lowerBound > line.startIndex ? line[line.index(before: range.lowerBound)] : " "
            if !before.isLetter, !line[range.upperBound...].hasPrefix("clear") {
                found.append("Color.<name>")
            }
        }
        // `.background(.red)`, `.tint(.red)`, `.fill(.red)`: an implicit member where a token should stand.
        let modifiers = [".background(.", ".tint(.", ".fill(.", ".stroke(.", ".foregroundStyle(.", ".foregroundColor(."]
            + [".border(.", ".accentColor(."]
        for modifier in modifiers {
            for range in line.ranges(of: modifier) where !line[range.upperBound...].hasPrefix("clear") {
                found.append(modifier)
            }
        }
        return found.map { "a literal color: \($0)" }
    }

    /// Every rule that fires on a line of a source.
    static func violations(_ line: String, file: String) -> [String] {
        var found = searching.filter { line.contains($0) }.map { "searches or formats text: \($0)" }
        // `Text("…")` with a literal is a localized key; with an interpolation it would read a name as one.
        if line.contains("Text(\"") {
            found.append("a Text from a literal")
        }
        found += localization(line, file: file)
        if drawing.contains(file) {
            found += sizes(line) + colors(line)
        }
        return found
    }

    // MARK: The scan, and the fixture that shows each rule fires

    @Test func `the folder is read`() throws {
        let names = try Self.sources().map(\.name)
        for name in [
            "NetworkRow.swift", "NetworkLedger.swift", "NetworkPage.swift", "NetworkLedgerView.swift",
            "NetworkLayout.swift", "NetworkText.swift", "NetworkSpoken.swift", "NetworkCells.swift",
            "NetworkGroup.swift", "NetworkStatus.swift", "NetworkSamples.swift", "NetworkPreviews.swift",
            "NetworkList.swift", "NetworkPageSamples.swift", "NetworkPageView.swift", "NetworkStateViews.swift",
        ] {
            #expect(names.contains(name), "\(name)")
        }
        #expect(Set(Self.drawing).isSubset(of: names) && names.contains(Self.words))
    }

    @Test func `no source breaks a rule of the scan`() throws {
        for (name, text) in try Self.sources() {
            for line in Self.code(text) {
                #expect(Self.violations(line, file: name).isEmpty, "\(name): \(line)")
            }
        }
    }

    /// One line for each rule, each of which the scan finds, so that a rule that stops matching fails here.
    @Test func `each rule fires on a line that breaks it`() {
        let drawn = "NetworkCells.swift"
        let breaking: [(file: String, line: String)] = [
            (drawn, "Text(verbatim: host).padding(.horizontal, 12)"),
            (drawn, ".padding(12)"),
            (drawn, ".frame(width: 120)"),
            (drawn, ".frame(minWidth: 100)"),
            (drawn, ".frame(maxWidth: 200)"),
            (drawn, ".frame(idealWidth: 3)"),
            (drawn, ".frame(minHeight: 44, maxHeight: 50)"),
            (drawn, ".font(.system(size: 13))"),
            (drawn, ".offset(x: 3, y: 4)"),
            (drawn, "let tint = Color.red"),
            (drawn, "let tint = Color(white: 0.5)"),
            (drawn, ".background(.red)"),
            (drawn, ".tint(.red)"),
            (drawn, ".fill(.red)"),
            (drawn, ".foregroundStyle(.secondary)"),
            ("NetworkStatus.swift", "var ink: Color { Color.blue }"),
            ("NetworkLayout.swift", "font(.system(size: 11, weight: weight.fontWeight))"),
            (drawn, "let found = host.range(of: domain)"),
            (drawn, "Text(\"\\(host)\")"),
            (drawn, "let shown = String(format: format, host)"),
            (drawn, "let key = String(localized: host)"),
            (drawn, "let key = String(localized: LocalizationValue(host))"),
            ("NetworkRow.swift", "let key = String(localized: \"A literal\")"),
            (Self.words, "localized: name,"),
            (Self.words, "let value = String.LocalizationValue(host)"),
            (Self.words, "let value = NSLocalizedString(host, comment: \"\")"),
            (drawn, "let text = Bundle.module.localizedString(forKey: host, value: nil, table: nil)"),
            (Self.words, "let text = Bundle.module.localizedString(forKey: \"Category\", value: nil, table: nil)"),
            ("NetworkSpoken.swift", "return bundle.localizedString(forKey: name, value: \"\", table: nil)"),
        ]
        for item in breaking {
            #expect(!Self.violations(item.line, file: item.file).isEmpty, "\(item.file): \(item.line)")
        }
    }

    /// Lines the rules must leave alone: tokens, constants, the clear color, a literal 0, a literal key made for fixed
    /// words, and a number that is not a size.
    @Test func `the rules leave lines that keep them alone`() {
        let drawn = "NetworkCells.swift"
        let fine: [(file: String, line: String)] = [
            (drawn, "Color.clear.frame(height: 0)"),
            (drawn, ".padding(.horizontal, 0)"),
            (drawn, ".padding(NetworkLayout.pageInsets)"),
            (drawn, ".frame(minWidth: widest, idealWidth: widest, maxWidth: .infinity, alignment: .topLeading)"),
            (drawn, ".frame(width: NetworkLayout.categorySymbol, height: NetworkLayout.categorySymbol)"),
            (drawn, ".foregroundStyle(SightColor.ink3)"),
            (drawn, ".background(SightColor.surface2)"),
            (drawn, ".background(.clear)"),
            (drawn, ".lineLimit(1)"),
            (drawn, ".font(.system(size: NetworkLayout.statusGlyph, weight: .semibold))"),
            (drawn, "Text(verbatim: words)"),
            ("NetworkLayout.swift", "static let categoryColumn: CGFloat = 148"),
            (Self.words, "localized: \"Category\","),
            (Self.words, "localized: \"+\\(count)\","),
            (Self.words, "localized: \"\\(count)+\","),
            (drawn, "let localizedName = row.title.spoken"),
            (drawn, "let strings = Bundle.module.localizations"),
        ]
        for item in fine {
            #expect(Self.violations(item.line, file: item.file).isEmpty, "\(item.file): \(item.line)")
        }
    }
}
