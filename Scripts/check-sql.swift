// SPDX-License-Identifier: Apache-2.0

// Checks that the store builds no SQL from values (hard rule 4, docs/engineering/security-privacy.md §5).
//
//     swift Scripts/check-sql.swift
//
// It allows only what is known to be safe, and reports everything else. In Packages/SightStore/Sources:
//
// - sql-not-from-storesql: every `sql` argument must be one `StoreSQL` constant and nothing more, followed by `,` or
//   `)`: `sql: StoreSQL.seriesIDs,`. Spaces and line breaks around it do not matter.
// - sql-builder-api: GRDB's ways of building SQL from Swift values: SQL interpolation (`literal:`, `SQL(`,
//   `SQLRequest`, `SQLLiteral`, `SQLInterpolation`), the query builder (`Table(`, `Column(`, `QueryInterfaceRequest`,
//   `SQLExpression`) and the record protocols. They bind values safely, but the store uses only fixed SQL, which is
//   simpler to review.
// - sqlite-direct: any `sqlite3_` call except the one file identity check on GRDB's writer (store.md §6).
// - storesql-elsewhere: outside a StoreSQL*.swift file, `StoreSQL` anywhere but before a `.`: a declaration, an
//   extension, or a local name, parameter or closure argument that would stand in for the real one.
// - storesql-built: in a StoreSQL*.swift file, any line that is not a comment, a blank line, `enum StoreSQL {`,
//   `extension StoreSQL {`, `}`, a `static let name = "text"` with no interpolation, or a `static let name = """`
//   block with no interpolation whose closing `"""` stands alone on its line.
//
// Outside the StoreSQL files, comments and the text of string literals are blanked before checking, so a word in a
// comment or a message is not code. First it runs on two fixture files of deliberate mistakes that are never built.
// Each line there that must be reported ends with `// expect: <rule>`; the check fails unless it reports exactly
// those lines, so a rule that stops catching its example fails the check.
//
// Prints one line per violation and exits with status 1 if there is any.

import Foundation

enum Rule: String, CaseIterable {
    case notFromStoreSQL = "sql-not-from-storesql"
    case builderAPI = "sql-builder-api"
    case sqliteDirect = "sqlite-direct"
    case storeSQLElsewhere = "storesql-elsewhere"
    case storeSQLBuilt = "storesql-built"

    var message: String {
        switch self {
        case .notFromStoreSQL: "passes SQL that is not exactly one StoreSQL constant; put the statement in StoreSQL"
        case .builderAPI: "builds SQL from Swift values; write fixed SQL in StoreSQL and bind the values"
        case .sqliteDirect: "calls SQLite directly; go through GRDB with SQL from StoreSQL"
        case .storeSQLElsewhere: "names StoreSQL other than to use its members; only StoreSQL*.swift may declare it"
        case .storeSQLBuilt: "is not a fixed string constant; StoreSQL holds only fixed text"
        }
    }
}

struct Finding: Hashable, Comparable {
    let line: Int
    let rule: Rule

    static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.line, lhs.rule.rawValue) < (rhs.line, rhs.rule.rawValue)
    }
}

/// Source text with comments and the contents of string literals replaced by spaces. Quotes and newlines stay, so a
/// literal still reads as a literal and line numbers do not change.
struct Blanking {
    private let text: [Unicode.Scalar]
    private var index = 0
    private var out = String.UnicodeScalarView()

    static func code(_ source: String) -> String {
        var scanner = Blanking(text: Array(source.unicodeScalars))
        scanner.run()
        return String(scanner.out)
    }

    private func at(_ offset: Int) -> Unicode.Scalar? {
        index + offset < text.count ? text[index + offset] : nil
    }

    private mutating func keep(_ count: Int = 1) {
        for _ in 0 ..< count where index < text.count {
            out.append(text[index])
            index += 1
        }
    }

    private mutating func blank(_ count: Int = 1) {
        for _ in 0 ..< count where index < text.count {
            out.append(text[index] == "\n" ? "\n" : " ")
            index += 1
        }
    }

    private mutating func run() {
        while index < text.count {
            if at(0) == "/", at(1) == "/" {
                while index < text.count, text[index] != "\n" {
                    blank()
                }
            } else if at(0) == "/", at(1) == "*" {
                blockComment()
            } else if at(0) == "\"" || (at(0) == "#" && (at(1) == "\"" || at(1) == "#")) {
                stringLiteral()
            } else {
                keep()
            }
        }
    }

    private mutating func blockComment() {
        var depth = 0
        repeat {
            if at(0) == "/", at(1) == "*" {
                depth += 1
                blank(2)
            } else if at(0) == "*", at(1) == "/" {
                depth -= 1
                blank(2)
            } else {
                blank()
            }
        } while depth > 0 && index < text.count
    }

    private mutating func stringLiteral() {
        var hashes = 0
        while at(0) == "#" {
            hashes += 1
            keep()
        }
        let multiline = at(0) == "\"" && at(1) == "\"" && at(2) == "\""
        let quotes = multiline ? 3 : 1
        keep(quotes)
        while index < text.count {
            if hashes == 0, at(0) == "\\" {
                blank(2)
            } else if closes(multiline: multiline, hashes: hashes) {
                keep(quotes + hashes)
                return
            } else if !multiline, at(0) == "\n" {
                return
            } else {
                blank()
            }
        }
    }

    private func closes(multiline: Bool, hashes: Int) -> Bool {
        let quotes = multiline ? 3 : 1
        return (0 ..< quotes).allSatisfy { at($0) == "\"" } && (0 ..< hashes).allSatisfy { at(quotes + $0) == "#" }
    }
}

enum SQLCheck {
    static let sources = "Packages/SightStore/Sources"
    static let fixtures = ["Scripts/fixtures/sql-violations.swift", "Scripts/fixtures/StoreSQL-violations.swift"]

    static func pattern(_ text: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: text, options: [.anchorsMatchLines])
    }

    static let sqlLabel = pattern(#"\bsql\s*:"#)
    static let allowedArgument = pattern(#"\A\s*StoreSQL\.[A-Za-z_][A-Za-z0-9_]*\s*[,)]"#)
    static let builderAPI = pattern(
        #"\bliteral\s*:|\bSQL\s*\(|\bSQLRequest\b|\bSQLLiteral\b|\bSQLInterpolation\b"#
            + #"|\bTable\s*[(<]|\bColumn\s*\(|\bQueryInterfaceRequest\b|\bSQLExpression\b"#
            + #"|\b(?:Fetchable|Persistable|MutablePersistable|Encodable|Table)Record\b"#
    )
    static let sqliteDirect = pattern(#"\bsqlite3_"#)
    static let identityCheck = #"let code = sqlite3_file_control(handle, "main", SQLITE_FCNTL_HAS_MOVED, &moved)"#
    static let declaresStoreSQL = pattern(#"\bStoreSQL\b(?!\s*\.)"#)

    /// The lines a StoreSQL file may have, outside a multi-line string.
    static let storeSQLLines = [
        #"^\s*$"#,
        #"^\s*//.*$"#,
        #"^\s*(?:enum|extension)\s+StoreSQL\s*\{\s*$"#,
        #"^\s*\}\s*$"#,
        #"^\s*static\s+let\s+[A-Za-z_][A-Za-z0-9_]*\s*=\s*"(?:[^"\\]|\\[^(#])*"\s*$"#,
    ].compactMap { pattern($0) }
    static let blockOpening = pattern(#"^\s*static\s+let\s+[A-Za-z_][A-Za-z0-9_]*\s*=\s*"""\s*$"#)
    static let blockClosing = pattern(#"^\s*"""\s*$"#)
    static let interpolation = pattern(##"\\#*\("##)

    static func matches(_ pattern: NSRegularExpression?, _ text: some StringProtocol) -> Bool {
        let text = String(text)
        return pattern?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    static func isStoreSQLFile(_ path: String) -> Bool {
        URL(filePath: path).lastPathComponent.hasPrefix("StoreSQL")
    }

    static func lineNumber(of offset: Int, in text: NSString) -> Int {
        text.substring(to: offset).count(where: { $0 == "\n" }) + 1
    }

    /// The rules' findings in a file of the store other than StoreSQL.
    static func storeFindings(in source: String) -> Set<Finding> {
        let code = Blanking.code(source)
        let text = code as NSString
        var found: Set<Finding> = []
        for match in sqlLabel?.matches(in: code, range: NSRange(location: 0, length: text.length)) ?? [] {
            let rest = text.substring(from: match.range.location + match.range.length)
            if !matches(allowedArgument, rest) {
                found.insert(Finding(line: lineNumber(of: match.range.location, in: text), rule: .notFromStoreSQL))
            }
        }
        let rules = [
            (Rule.builderAPI, builderAPI),
            (.sqliteDirect, sqliteDirect),
            (.storeSQLElsewhere, declaresStoreSQL),
        ]
        for (rule, pattern) in rules {
            for match in pattern?.matches(in: code, range: NSRange(location: 0, length: text.length)) ?? [] {
                found.insert(Finding(line: lineNumber(of: match.range.location, in: text), rule: rule))
            }
        }
        return found
    }

    /// The findings in a StoreSQL file: every line must be one the file may have.
    static func storeSQLFindings(in source: String) -> Set<Finding> {
        var found: Set<Finding> = []
        var inBlock = false
        for (offset, line) in source.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let number = offset + 1
            let allowed: Bool
            if inBlock {
                if line.contains("\"\"\"") {
                    inBlock = false
                    allowed = matches(blockClosing, line)
                } else {
                    allowed = !matches(interpolation, line)
                }
            } else if matches(blockOpening, line) {
                inBlock = true
                allowed = true
            } else {
                allowed = storeSQLLines.contains { matches($0, line) }
            }
            if !allowed {
                found.insert(Finding(line: number, rule: .storeSQLBuilt))
            }
        }
        return found
    }

    static func findings(in source: String, path: String) -> Set<Finding> {
        isStoreSQLFile(path) ? storeSQLFindings(in: source) : storeFindings(in: source)
    }

    static func expectations(in source: String) -> Set<Finding> {
        var expected: Set<Finding> = []
        for (offset, line) in source.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            guard let range = line.range(of: "// expect: ") else { continue }
            if let rule = Rule(rawValue: line[range.upperBound...].trimmingCharacters(in: .whitespaces)) {
                expected.insert(Finding(line: offset + 1, rule: rule))
            }
        }
        return expected
    }

    static func checkFixtures(root: URL) -> [String] {
        var problems: [String] = []
        var seen: Set<Rule> = []
        for fixture in fixtures {
            guard let source = try? String(contentsOf: root.appending(path: fixture), encoding: .utf8) else {
                problems.append("\(fixture): error: could not read the fixture")
                continue
            }
            let expected = expectations(in: source)
            let found = findings(in: source, path: fixture)
            seen.formUnion(expected.map(\.rule))
            for missed in expected.subtracting(found).sorted() {
                problems
                    .append("\(fixture):\(missed.line): error: the check missed this \(missed.rule.rawValue) example")
            }
            for extra in found.subtracting(expected).sorted() {
                problems
                    .append("\(fixture):\(extra.line): error: \(extra.rule.rawValue) reported on a line with no mark")
            }
        }
        for rule in Rule.allCases where !seen.contains(rule) {
            problems.append("Scripts/fixtures: error: no fixture has an example of \(rule.rawValue)")
        }
        if problems.isEmpty {
            print("Caught every deliberate mistake in the SQL fixtures.")
        }
        return problems
    }

    static func checkStore(root: URL) -> [String] {
        let folder = root.appending(path: sources)
        let identityFile = folder.appending(path: "SightStore/SightDatabase+Unchecked.swift")
        guard let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil) else {
            return ["\(sources): error: could not read the folder"]
        }
        let files = enumerator.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        var problems: [String] = []
        for file in files.sorted(by: { $0.path < $1.path }) {
            let path = sources + "/" + file.lastPathComponent
            guard let source = try? String(contentsOf: file, encoding: .utf8) else {
                problems.append("\(path): error: could not read the file")
                continue
            }
            for finding in findings(in: source, path: path).sorted() {
                if finding.rule == .sqliteDirect, file.path == identityFile.path {
                    let line = source.components(separatedBy: "\n")[finding.line - 1]
                    guard line.trimmingCharacters(in: .whitespaces) != identityCheck else { continue }
                }
                problems.append("\(path):\(finding.line): error: \(finding.rule.message)")
            }
        }
        return problems
    }
}

let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let problems = SQLCheck.checkFixtures(root: root) + SQLCheck.checkStore(root: root)
for problem in problems {
    print(problem)
}

if problems.isEmpty {
    print("SQL rules hold.")
} else {
    print("\(problems.count) SQL rule violation(s). The rule is hard rule 4 in CLAUDE.md.")
    exit(1)
}
