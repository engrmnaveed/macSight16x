// SPDX-License-Identifier: Apache-2.0

// Checks the logging rules in docs/engineering/security-privacy.md §5.
//
//     swift Scripts/check-logging.swift
//
// Product code is every Swift file under App/, Extensions/, Helper/ and the Sources folder of each package.
// Tests and Scripts/ are not product code. In product code it reports:
//
// - direct-log: logging or printing other than through SightLog in SightCore: os.Logger, OSLog, os_log, signposts,
//   NSLog, print, debugPrint and dump. Only SightLog.swift may use the unified log.
// - public-observed: an interpolation that makes observed text public: `untrusted` and `privacy: .public` inside
//   the same `\( )`.
// - public-text-type: a declaration that String, Substring, Character or ObservedString is PubliclyLoggable.
//
// Comments and the text of string literals are skipped, so a word in a comment or a message is not a call. Code
// inside an interpolation is checked.
//
// First it runs on Scripts/fixtures/logging-violations.swift, a file of deliberate mistakes that is never built.
// Each line there that must be reported ends with `// expect: <rule>`. The check fails unless it reports exactly
// those lines, so a rule that stops catching its example fails the check.
//
// Prints one line per violation and exits with status 1 if there is any.

import Foundation

/// A logging rule, named as the fixture's `// expect:` marks name it.
enum Rule: String, CaseIterable, Comparable {
    case directLog = "direct-log"
    case publicObserved = "public-observed"
    case publicTextType = "public-text-type"

    var message: String {
        switch self {
        case .directLog:
            "logs or prints directly; log through SightLog in SightCore"
        case .publicObserved:
            "makes observed text public in a log message; leave out privacy: so it stays private"
        case .publicTextType:
            "declares a text type PubliclyLoggable; text may have been observed and is never public"
        }
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// One broken rule, by line.
struct Finding: Hashable, Comparable {
    let line: Int
    let rule: Rule

    static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.line, lhs.rule) < (rhs.line, rhs.rule)
    }
}

/// A source file with comments and the text of string literals blanked out. Newlines stay, so line numbers do not
/// change. Code inside interpolations stays, and each interpolation is also kept apart with the line it starts on.
struct CodeView {
    let lines: [String]
    let interpolations: [(line: Int, code: String)]

    init(_ source: String) {
        var scanner = SourceScanner(source)
        scanner.run()
        lines = String(String.UnicodeScalarView(scanner.code))
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
        interpolations = scanner.interpolations
    }
}

/// Walks a source file once, knowing at each point whether it is in code or in a string literal.
struct SourceScanner {
    private enum Context {
        case code(parens: Int, interpolationStart: Int?)
        case string(multiline: Bool, hashes: Int)
    }

    private let text: [Unicode.Scalar]
    private let lineAt: [Int]
    private var stack: [Context] = [.code(parens: 0, interpolationStart: nil)]
    private var index = 0

    /// The source with comments and string text replaced by spaces.
    private(set) var code: [Unicode.Scalar]

    /// The code inside each interpolation, with the line it starts on.
    private(set) var interpolations: [(line: Int, code: String)] = []

    init(_ source: String) {
        text = Array(source.unicodeScalars)
        code = text
        var lineAt: [Int] = []
        var line = 1
        for scalar in text {
            lineAt.append(line)
            if scalar == "\n" {
                line += 1
            }
        }
        self.lineAt = lineAt
    }

    mutating func run() {
        while index < text.count, let context = stack.last {
            switch context {
            case let .code(parens, start):
                stepInCode(parens: parens, interpolationStart: start)
            case let .string(multiline, hashes):
                stepInString(multiline: multiline, hashes: hashes)
            }
        }
    }

    private func at(_ position: Int) -> Unicode.Scalar? {
        position < text.count ? text[position] : nil
    }

    private mutating func blank(_ range: Range<Int>) {
        for position in range.clamped(to: 0 ..< text.count) where text[position] != "\n" {
            code[position] = " "
        }
    }

    private mutating func stepInCode(parens: Int, interpolationStart start: Int?) {
        let current = text[index]
        if current == "/", at(index + 1) == "/" {
            skipLineComment()
        } else if current == "/", at(index + 1) == "*" {
            skipBlockComment()
        } else if current == "#" || current == "\"" {
            openString()
        } else if current == "(" {
            stack[stack.count - 1] = .code(parens: parens + 1, interpolationStart: start)
            index += 1
        } else if current == ")", parens == 0, let start {
            let interpolated = String(String.UnicodeScalarView(code[start ..< index]))
            interpolations.append((line: lineAt[start], code: interpolated))
            stack.removeLast()
            index += 1
        } else if current == ")" {
            stack[stack.count - 1] = .code(parens: max(parens - 1, 0), interpolationStart: start)
            index += 1
        } else {
            index += 1
        }
    }

    private mutating func stepInString(multiline: Bool, hashes: Int) {
        let current = text[index]
        let escape = current == "\\" && (0 ..< hashes).allSatisfy { at(index + 1 + $0) == "#" }
        if escape {
            let next = index + 1 + hashes
            blank(index ..< next + 1)
            index = next + 1
            if at(next) == "(" {
                stack.append(.code(parens: 0, interpolationStart: index))
            }
        } else if current == "\"", closesString(multiline: multiline, hashes: hashes) {
            index += (multiline ? 3 : 1) + hashes
            stack.removeLast()
        } else {
            blank(index ..< index + 1)
            index += 1
        }
    }

    private mutating func skipLineComment() {
        var end = index
        while end < text.count, text[end] != "\n" {
            end += 1
        }
        blank(index ..< end)
        index = end
    }

    /// Block comments nest in Swift.
    private mutating func skipBlockComment() {
        var depth = 0
        var end = index
        repeat {
            if at(end) == "/", at(end + 1) == "*" {
                depth += 1
                end += 2
            } else if at(end) == "*", at(end + 1) == "/" {
                depth -= 1
                end += 2
            } else {
                end += 1
            }
        } while depth > 0 && end < text.count
        blank(index ..< end)
        index = end
    }

    /// Opens a string literal at a quote, or at the `#` signs of a raw one. Other `#` (`#if`, `#available`) is code.
    private mutating func openString() {
        var hashes = 0
        while at(index + hashes) == "#" {
            hashes += 1
        }
        let quote = index + hashes
        guard at(quote) == "\"" else {
            index = max(quote, index + 1)
            return
        }
        let multiline = at(quote + 1) == "\"" && at(quote + 2) == "\""
        index = quote + (multiline ? 3 : 1)
        stack.append(.string(multiline: multiline, hashes: hashes))
    }

    private func closesString(multiline: Bool, hashes: Int) -> Bool {
        let quotes = multiline ? 3 : 1
        return (0 ..< quotes).allSatisfy { at(index + $0) == "\"" }
            && (0 ..< hashes).allSatisfy { at(index + quotes + $0) == "#" }
    }
}

enum LoggingCheck {
    /// The one file that may use the unified log directly.
    static let facade = "Packages/SightCore/Sources/SightCore/SightLog.swift"

    /// The deliberate mistakes the check must catch.
    static let fixture = "Scripts/fixtures/logging-violations.swift"

    /// Folders of product code outside `Packages/`. Each package's `Sources` folder is product code too.
    static let productFolders = ["App", "Extensions", "Helper"]

    static let directLog = pattern(
        #"\b(?:Logger|OSLog|OSSignposter|NSLog|os_log\w*|os_signpost\w*)\b"#
            + #"|(?:(?<![\w.])|\bSwift\s*\.\s*)(?:print|debugPrint|dump)\s*\("#
    )
    static let publicPrivacy = pattern(#"\bprivacy\s*:\s*\.public\b"#)
    static let untrusted = pattern(#"\buntrusted\b"#)
    static let textConformance = pattern(
        #"\bextension\s+(?:(?:Swift|SightCore)\s*\.\s*)?(?:String|Substring|Character|ObservedString)\s*:"#
            + #"[^{]*\bPubliclyLoggable\b"#
    )
    static let expectMark = pattern(#"//\s*expect:\s*([\w-]+(?:\s*,\s*[\w-]+)*)"#)

    static func pattern(_ text: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: text)
    }

    static func matches(_ pattern: NSRegularExpression?, _ text: String) -> Bool {
        pattern?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// What the rules find in one file's source.
    static func findings(in source: String, mayUseUnifiedLog: Bool) -> Set<Finding> {
        let view = CodeView(source)
        var findings: Set<Finding> = []
        for (offset, line) in view.lines.enumerated() {
            if !mayUseUnifiedLog, matches(directLog, line) {
                findings.insert(Finding(line: offset + 1, rule: .directLog))
            }
            if matches(textConformance, line) {
                findings.insert(Finding(line: offset + 1, rule: .publicTextType))
            }
        }
        for interpolation in view.interpolations
            where matches(publicPrivacy, interpolation.code) && matches(untrusted, interpolation.code)
        {
            findings.insert(Finding(line: interpolation.line, rule: .publicObserved))
        }
        return findings
    }

    /// The findings the fixture's `// expect:` marks ask for. A mark that names no rule is returned in `unknown`.
    static func expectations(in source: String) -> (expected: Set<Finding>, unknown: [String]) {
        var expected: Set<Finding> = []
        var unknown: [String] = []
        for (offset, line) in source.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let line = String(line)
            guard let match = expectMark?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                  let names = Range(match.range(at: 1), in: line)
            else {
                continue
            }
            for name in line[names].split(separator: ",") {
                let name = name.trimmingCharacters(in: .whitespaces)
                if let rule = Rule(rawValue: name) {
                    expected.insert(Finding(line: offset + 1, rule: rule))
                } else {
                    unknown.append("\(fixture):\(offset + 1): error: no rule is named \(name)")
                }
            }
        }
        return (expected, unknown)
    }

    /// Checks that the rules report exactly the fixture's marked lines. Returns one message per difference.
    static func checkFixture(root: URL) -> [String] {
        guard let source = try? String(contentsOf: root.appending(path: fixture), encoding: .utf8) else {
            return ["\(fixture): error: could not read the fixture"]
        }
        let (expected, unknown) = expectations(in: source)
        let found = findings(in: source, mayUseUnifiedLog: false)
        var problems = unknown
        for rule in Rule.allCases where !expected.contains(where: { $0.rule == rule }) {
            problems.append("\(fixture): error: the fixture has no example of \(rule.rawValue)")
        }
        for missed in expected.subtracting(found).sorted() {
            problems.append("\(fixture):\(missed.line): error: the check missed this \(missed.rule.rawValue) example")
        }
        for extra in found.subtracting(expected).sorted() {
            problems.append("\(fixture):\(extra.line): error: \(extra.rule.rawValue) reported on a line with no mark")
        }
        if problems.isEmpty {
            print("Caught all \(expected.count) deliberate mistakes in \(fixture).")
        }
        return problems
    }

    /// Every product source file, relative to the root, sorted.
    static func productFiles(root: URL) -> [String] {
        var folders = productFolders
        let packages = (try? FileManager.default.contentsOfDirectory(atPath: root.appending(path: "Packages").path))
            ?? []
        folders += packages.map { "Packages/\($0)/Sources" }
        var files: [String] = []
        for folder in folders {
            let url = root.appending(path: folder)
            guard let enumerator = FileManager.default.enumerator(atPath: url.path) else { continue }
            for case let path as String in enumerator
                where path.hasSuffix(".swift") && !path.split(separator: "/").contains(".build")
            {
                files.append("\(folder)/\(path)")
            }
        }
        return files.sorted()
    }

    /// Checks every product file. Returns one message per violation.
    static func checkProduct(root: URL) -> [String] {
        var problems: [String] = []
        let files = productFiles(root: root)
        for file in files {
            guard let source = try? String(contentsOf: root.appending(path: file), encoding: .utf8) else {
                problems.append("\(file): error: could not read the file")
                continue
            }
            for finding in findings(in: source, mayUseUnifiedLog: file == facade).sorted() {
                problems.append("\(file):\(finding.line): error: \(finding.rule.message)")
            }
        }
        if problems.isEmpty {
            print("Logging rules hold in \(files.count) product files.")
        }
        return problems
    }
}

let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let problems = LoggingCheck.checkFixture(root: root) + LoggingCheck.checkProduct(root: root)
for problem in problems {
    print(problem)
}

if !problems.isEmpty {
    print("\(problems.count) logging rule problem(s). The rules are in docs/engineering/security-privacy.md §5.")
    exit(1)
}
