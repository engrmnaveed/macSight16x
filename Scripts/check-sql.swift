// SPDX-License-Identifier: Apache-2.0

// Checks that the store builds no SQL from values (hard rule 4, docs/engineering/security-privacy.md §5).
//
//     swift Scripts/check-sql.swift
//
// In Packages/SightStore/Sources, all SQL is fixed text in `StoreSQL`, in files named StoreSQL*.swift, and values
// travel only as bound arguments. It reports:
//
// - sql-not-from-storesql: an `sql:` argument that is not a member of `StoreSQL`.
// - sql-builder-api: GRDB's ways of building SQL from Swift values (`literal:`, `SQL(`, `SQLRequest`, `SQLLiteral`,
//   `SQLInterpolation`). They bind values safely, but the rule is simpler to review with one way of writing SQL.
// - storesql-elsewhere: `StoreSQL` declared or extended outside a StoreSQL*.swift file.
// - storesql-built: in a StoreSQL*.swift file, an interpolation, a `+` outside a string, or a function or computed
//   property, any of which could put a value into SQL text.
//
// Comment lines are skipped. First it runs on the two fixture files below, files of deliberate mistakes that are
// never built. Each line there that must be reported ends with `// expect: <rule>`. The check fails unless it reports
// exactly those lines, so a rule that stops catching its example fails the check.
//
// Prints one line per violation and exits with status 1 if there is any.

import Foundation

enum Rule: String, CaseIterable {
    case notFromStoreSQL = "sql-not-from-storesql"
    case builderAPI = "sql-builder-api"
    case storeSQLElsewhere = "storesql-elsewhere"
    case storeSQLBuilt = "storesql-built"

    var message: String {
        switch self {
        case .notFromStoreSQL: "passes SQL that is not a member of StoreSQL; put the statement in StoreSQL"
        case .builderAPI: "builds SQL from Swift values; write fixed SQL in StoreSQL and bind the values"
        case .storeSQLElsewhere: "declares or extends StoreSQL outside a StoreSQL*.swift file"
        case .storeSQLBuilt: "builds SQL text in StoreSQL; keep only fixed string literals there"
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

enum SQLCheck {
    static let sources = "Packages/SightStore/Sources"
    static let fixtures = ["Scripts/fixtures/sql-violations.swift", "Scripts/fixtures/StoreSQL-violations.swift"]

    static func pattern(_ text: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: text)
    }

    static let sqlArgument = pattern(#"\bsql:(?!\s*StoreSQL\.)"#)
    static let builderAPI = pattern(#"\bliteral:|\bSQL\(|\bSQLRequest\b|\bSQLLiteral\b|\bSQLInterpolation\b"#)
    static let declaresStoreSQL = pattern(#"\b(?:extension|enum|struct|class)\s+StoreSQL\b"#)
    static let interpolation = pattern(##"\\#*\("##)
    static let builtInCode = pattern(#"\+|\bfunc\b|\bvar\b"#)

    static func matches(_ pattern: NSRegularExpression?, _ text: String) -> Bool {
        pattern?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    static func isStoreSQLFile(_ path: String) -> Bool {
        URL(filePath: path).lastPathComponent.hasPrefix("StoreSQL")
    }

    /// The rules' findings in one file. Text inside a triple-quoted string is SQL, not code.
    static func findings(in source: String, isStoreSQL: Bool) -> Set<Finding> {
        var found: Set<Finding> = []
        var inString = false
        for (offset, line) in source.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            let text = String(line)
            let trimmed = text.trimmingCharacters(in: .whitespaces)
            let quotes = text.components(separatedBy: "\"\"\"").count - 1
            let wasInString = inString
            if quotes % 2 == 1 {
                inString.toggle()
            }
            if trimmed.hasPrefix("//") {
                continue
            }
            let number = offset + 1
            if isStoreSQL {
                if matches(interpolation, text) || (!wasInString && quotes == 0 && matches(builtInCode, code(text))) {
                    found.insert(Finding(line: number, rule: .storeSQLBuilt))
                }
                continue
            }
            if matches(sqlArgument, text) {
                found.insert(Finding(line: number, rule: .notFromStoreSQL))
            }
            if matches(builderAPI, text) {
                found.insert(Finding(line: number, rule: .builderAPI))
            }
            if matches(declaresStoreSQL, text) {
                found.insert(Finding(line: number, rule: .storeSQLElsewhere))
            }
        }
        return found
    }

    /// A line without its single-line string literals and trailing comment, so a `+` in either is not code.
    static func code(_ line: String) -> String {
        var result = ""
        var inString = false
        var previous: Character = " "
        for character in line {
            if !inString, character == "/", previous == "/" {
                result.removeLast()
                break
            }
            if character == "\"", previous != "\\" {
                inString.toggle()
            } else if !inString {
                result.append(character)
            }
            previous = character
        }
        return result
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
            let found = findings(in: source, isStoreSQL: isStoreSQLFile(fixture))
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
            for finding in findings(in: source, isStoreSQL: isStoreSQLFile(path)).sorted() {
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
