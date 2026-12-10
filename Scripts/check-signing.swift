// SPDX-License-Identifier: Apache-2.0

// Checks that a code requirement is made in one place only, from one literal (docs/engineering/architecture.md §16.9,
// docs/engineering/actors-and-agents.md §3).
//
//     swift Scripts/check-signing.swift
//
// A requirement decides whether a signature's team and identifier can be trusted, so it is never built from anything
// read. In every Swift file of the folders that hold the repository's code (App, Extensions, Helper, Packages,
// Scripts, Tests), outside build folders and Scripts/fixtures, with comments taken out and a call's name looked for
// only outside string literals:
//
// - requirement-elsewhere: `SecRequirementCreateWithString` anywhere but the two places named in `places`;
// - requirement-not-literal: in one of those places, a use whose first argument is not exactly what that place must
//   pass: in the product, the literal `"anchor apple generic"` (with or without `as CFString`); in the probe, its
//   constant `AppleAnchorCheck.requirementText`;
// - requirement-second-call: in one of those places, any use after the first;
// - requirement-other-api: any other call that makes a requirement, or checks code against text, anywhere:
//   `SecRequirementCreateWithStringAndErrors`, `SecRequirementCreateWithData`, `SecRequirementCreateGroup`,
//   `SecTaskValidateForRequirement`.
//
// The probe (Scripts/probe) is a developer tool that does not ship. It makes its one requirement from its constant,
// which its own tests hold to the same text (`SourceRulesTests`), so its call is the second place.
//
// First it runs on two fixture files of deliberate mistakes that are never built, one read as a file of no place and
// one as the product's place. Each line there that must be reported ends with `// expect: <rule>`; the check fails
// unless it reports exactly those lines. It also fails if a place it names does not exist, or holds no call.
//
// Prints one line per violation and exits with status 1 if there is any.

// `swift` runs a script from a single file, so the source cleaner here repeats check-imports.swift's.

import Foundation

enum Rule: String, CaseIterable {
    case elsewhere = "requirement-elsewhere"
    case notLiteral = "requirement-not-literal"
    case secondCall = "requirement-second-call"
    case otherAPI = "requirement-other-api"

    var message: String {
        switch self {
        case .elsewhere: "makes a code requirement outside the one file that may (AppleAnchorCheck.swift)"
        case .notLiteral: "makes a code requirement from something other than the fixed text \"anchor apple generic\""
        case .secondCall: "makes a second code requirement; the fixed text is written once, at one call"
        case .otherAPI: "uses a call that makes a code requirement, or checks code against text; use AppleAnchorCheck"
        }
    }
}

/// A file that may make a requirement, and what its one call must pass as the text.
struct Place {
    let path: String
    /// The call as it must read, from its name to the comma after the text.
    let pattern: String
}

enum SigningCheck {
    static let call = "SecRequirementCreateWithString"
    static let otherCalls = [
        "SecRequirementCreateWithStringAndErrors", "SecRequirementCreateWithData", "SecRequirementCreateGroup",
        "SecTaskValidateForRequirement",
    ]

    static let product = Place(
        path: "Packages/SightSampling/Sources/SightSampling/Live/AppleAnchorCheck.swift",
        pattern: #"\ASecRequirementCreateWithString\s*\(\s*"anchor apple generic"\s*(?:as\s+CFString\s*)?,"#
    )
    static let probe = Place(
        path: "Scripts/probe/Sources/ProbeKit/LiveSystem.swift",
        pattern: #"\ASecRequirementCreateWithString\s*\(\s*AppleAnchorCheck\.requirementText\s+as\s+CFString\s*,"#
    )
    static let places = [product, probe]

    static let elsewhereFixture = "Scripts/fixtures/signing-requirement-elsewhere.swift"
    static let placeFixture = "Scripts/fixtures/signing-requirement-place.swift"
    static let mark = "// expect: "

    /// The folders that hold the repository's Swift code (CLAUDE.md, "Layout"). Other folders are not code, and a
    /// checkout may hold copies of the repository elsewhere, such as working trees under `.claude/`.
    static let codeFolders = ["App", "Extensions", "Helper", "Packages", "Scripts", "Tests"]

    /// Folders inside those that are not checked: build output, and the fixtures of deliberate mistakes.
    static let skipped = [".build", "DerivedData", "Scripts/fixtures"]

    /// Every finding in one file's text, read as `place` (or as a file of no place), by line.
    static func findings(in text: String, place: Place?) -> [(line: Int, rule: Rule)] {
        let kept = Array(SourceCleaner.clean(text, keepingStrings: true).unicodeScalars)
        let blanked = Array(SourceCleaner.clean(text, keepingStrings: false).unicodeScalars)
        guard kept.count == blanked.count else { return [(1, .notLiteral)] }
        var found: [(line: Int, rule: Rule)] = []
        var calls = 0
        for name in [call] + otherCalls {
            for offset in occurrences(of: name, in: blanked) {
                let line = blanked[..<offset].count(where: { $0 == "\n" }) + 1
                guard name == call else {
                    found.append((line, .otherAPI))
                    continue
                }
                guard let place else {
                    found.append((line, .elsewhere))
                    continue
                }
                calls += 1
                let rest = String(String.UnicodeScalarView(kept[offset...]))
                let reads = rest.range(of: place.pattern, options: .regularExpression) != nil
                if !reads {
                    found.append((line, .notLiteral))
                } else if calls > 1 {
                    found.append((line, .secondCall))
                }
            }
        }
        return found.sorted { ($0.line, $0.rule.rawValue) < ($1.line, $1.rule.rawValue) }
    }

    /// Where a name stands as a whole word in code, as scalar offsets.
    static func occurrences(of name: String, in code: [Unicode.Scalar]) -> [Int] {
        let target = Array(name.unicodeScalars)
        guard code.count >= target.count else { return [] }
        var offsets: [Int] = []
        for start in 0 ... (code.count - target.count) where code[start] == target[0] {
            guard Array(code[start ..< start + target.count]) == target else { continue }
            let before = start > 0 ? code[start - 1] : nil
            let after = start + target.count < code.count ? code[start + target.count] : nil
            if !isIdentifier(before), !isIdentifier(after) {
                offsets.append(start)
            }
        }
        return offsets
    }

    static func isIdentifier(_ scalar: Unicode.Scalar?) -> Bool {
        guard let scalar else { return false }
        return scalar == "_" || scalar.properties.isAlphabetic || ("0" ... "9").contains(scalar)
    }

    /// Every Swift file in the code folders that is checked, by its path from the root.
    static func swiftFiles(root: URL) -> [String] {
        let rootPath = root.standardizedFileURL.path + "/"
        var files: [String] = []
        for folder in codeFolders {
            guard let enumerator = FileManager.default.enumerator(
                at: root.appending(path: folder),
                includingPropertiesForKeys: nil
            ) else { continue }
            for case let url as URL in enumerator {
                let path = String(url.standardizedFileURL.path.dropFirst(rootPath.count))
                if skipped.contains(where: { path == $0 || path.hasSuffix("/" + $0) || path.hasPrefix($0 + "/") }) {
                    enumerator.skipDescendants()
                    continue
                }
                if url.pathExtension == "swift" {
                    files.append(path)
                }
            }
        }
        return files.sorted()
    }

    /// Checks that the rules report exactly the marked lines of the two fixtures.
    static func selfTest(root: URL) -> [String] {
        var errors: [String] = []
        for (fixture, place) in [(elsewhereFixture, nil as Place?), (placeFixture, product)] {
            guard let text = try? String(contentsOf: root.appending(path: fixture), encoding: .utf8) else {
                errors.append("\(fixture): error: could not read the fixture")
                continue
            }
            var marked: [Int: Set<String>] = [:]
            for (offset, line) in text.components(separatedBy: "\n").enumerated() {
                if let range = line.range(of: mark) {
                    marked[offset + 1, default: []].insert(String(line[range.upperBound...]))
                }
            }
            var reported: [Int: Set<String>] = [:]
            for finding in findings(in: text, place: place) {
                reported[finding.line, default: []].insert(finding.rule.rawValue)
            }
            for line in Set(marked.keys).union(reported.keys).sorted() where marked[line] != reported[line] {
                errors.append("\(fixture):\(line): error: expected \(marked[line]?.sorted() ?? []), "
                    + "the check reported \(reported[line]?.sorted() ?? [])")
            }
            let rules = Set(reported.values.flatMap(\.self))
            if place == nil, !rules.isSuperset(of: [Rule.elsewhere.rawValue, Rule.otherAPI.rawValue]) {
                errors.append("\(fixture): error: the fixture must show a requirement made elsewhere and another call")
            }
            if place != nil, !rules.isSuperset(of: [Rule.notLiteral.rawValue, Rule.secondCall.rawValue]) {
                errors.append("\(fixture): error: the fixture must show a call that is not the literal, and a second")
            }
        }
        return errors
    }

    static func run(root: URL) -> [String] {
        var errors = selfTest(root: root)
        var calls: [String: Int] = [:]
        for path in swiftFiles(root: root) {
            guard let text = try? String(contentsOf: root.appending(path: path), encoding: .utf8) else {
                errors.append("\(path): error: could not read the file")
                continue
            }
            let place = places.first { $0.path == path }
            if place != nil {
                calls[path] = occurrences(of: call, in: Array(SourceCleaner.clean(text, keepingStrings: false)
                        .unicodeScalars)).count
            }
            for finding in findings(in: text, place: place) {
                errors.append("\(path):\(finding.line): error: [\(finding.rule.rawValue)] \(finding.rule.message)")
            }
        }
        for place in places where calls[place.path, default: 0] == 0 {
            errors.append("\(place.path): error: this place must exist and make its one requirement; "
                + "the check names it")
        }
        return errors
    }
}

/// Takes the comments out of Swift source, and optionally the text inside string literals, leaving every other
/// character and every newline where it was: one character of the result for each of the source. The same as in
/// check-imports.swift.
struct SourceCleaner {
    /// How a string literal opens: after some `#`, one `"` or three.
    private struct Opening {
        let hashes: Int
        let quotes: Int
    }

    private let scalars: [Unicode.Scalar]
    private let keepsStrings: Bool
    private var position = 0
    private var output = String.UnicodeScalarView()

    /// `text` without its comments, and without the text of its string literals unless `keepingStrings`.
    static func clean(_ text: String, keepingStrings: Bool) -> String {
        var cleaner = SourceCleaner(scalars: Array(text.unicodeScalars), keepsStrings: keepingStrings)
        cleaner.scanCode(insideInterpolation: false)
        return String(cleaner.output)
    }

    /// Copies code to the end of the text, or, inside an interpolation, to the `)` that closes it, which is left.
    private mutating func scanCode(insideInterpolation: Bool) {
        var depth = 0
        while let scalar = peek() {
            if scalar == "/", peek(1) == "/" {
                blankLineComment()
            } else if scalar == "/", peek(1) == "*" {
                blankBlockComment()
            } else if let opening = stringOpening() {
                copyString(opening)
            } else if insideInterpolation, scalar == ")", depth == 0 {
                return
            } else {
                if insideInterpolation, scalar == "(" {
                    depth += 1
                } else if insideInterpolation, scalar == ")" {
                    depth -= 1
                }
                copy()
            }
        }
    }

    private mutating func blankLineComment() {
        while let scalar = peek(), scalar != "\n", scalar != "\r" {
            blank()
        }
    }

    private mutating func blankBlockComment() {
        var depth = 0
        while let scalar = peek() {
            if scalar == "/", peek(1) == "*" {
                depth += 1
                blank(2)
            } else if scalar == "*", peek(1) == "/" {
                depth -= 1
                blank(2)
                if depth == 0 {
                    return
                }
            } else {
                blank()
            }
        }
    }

    private func stringOpening() -> Opening? {
        var hashes = 0
        while peek(hashes) == "#" {
            hashes += 1
        }
        guard peek(hashes) == "\"" else { return nil }
        let isMultiline = peek(hashes + 1) == "\"" && peek(hashes + 2) == "\""
        return Opening(hashes: hashes, quotes: isMultiline ? 3 : 1)
    }

    /// Whether the text at an offset is `count` of `scalar`.
    private func peeks(_ scalar: Unicode.Scalar, _ count: Int, at offset: Int = 0) -> Bool {
        (0 ..< count).allSatisfy { peek(offset + $0) == scalar }
    }

    /// Copies a string literal, from its opening to its end; the text inside is blanked unless strings are kept.
    private mutating func copyString(_ opening: Opening) {
        copy(opening.hashes + opening.quotes)
        while let scalar = peek() {
            if scalar == "\\", peeks("#", opening.hashes, at: 1) {
                copy(1 + opening.hashes)
                copyEscaped()
            } else if peeks("\"", opening.quotes), peeks("#", opening.hashes, at: opening.quotes) {
                copy(opening.quotes + opening.hashes)
                return
            } else if opening.quotes == 1, scalar == "\n" {
                return
            } else {
                copyText()
            }
        }
    }

    /// What follows a backslash: an interpolation, which is code, or one character of text.
    private mutating func copyEscaped() {
        if peek() == "(" {
            copy()
            scanCode(insideInterpolation: true)
        } else {
            copyText()
        }
    }

    private func peek(_ offset: Int = 0) -> Unicode.Scalar? {
        position + offset < scalars.count ? scalars[position + offset] : nil
    }

    private mutating func copy(_ count: Int = 1) {
        for _ in 0 ..< count {
            guard let scalar = peek() else { return }
            output.append(scalar)
            position += 1
        }
    }

    /// Copies one character of a string's text, or a space for it.
    private mutating func copyText() {
        if keepsStrings {
            copy()
        } else {
            blank()
        }
    }

    /// Replaces characters by spaces, except the ends of lines.
    private mutating func blank(_ count: Int = 1) {
        for _ in 0 ..< count {
            guard let scalar = peek() else { return }
            output.append(scalar == "\n" || scalar == "\r" ? scalar : " ")
            position += 1
        }
    }
}

let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let errors = SigningCheck.run(root: root)
for error in errors {
    print(error)
}

if errors.isEmpty {
    print("A code requirement is made in one place, from the fixed text.")
} else {
    print("\(errors.count) signing rule violation(s). The rule is in docs/engineering/architecture.md §16.9.")
    exit(1)
}
