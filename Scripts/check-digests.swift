// SPDX-License-Identifier: Apache-2.0

// Checks that every data file the app bundles has the SHA-256 digest compiled into the app for it
// (docs/engineering/architecture.md §11.1).
//
//     swift Scripts/check-digests.swift
//
// The list is Packages/SightActors/Sources/SightActorsSessions/CompiledDigests.swift, the one place a digest is
// written. Each entry there is `CompiledDigest(file: "<path from the repository's root>", sha256: "<digest>")`, both
// values plain text, in that order; spaces and line breaks between the parts do not matter, and comments are skipped.
// For each entry the check reads the file, computes its SHA-256 digest with CryptoKit, and reports:
//
// - digest-entry-unreadable: a `CompiledDigest(` that is not written that way, so that it cannot be checked;
// - digest-not-hex: a digest that is not 64 lower-case hex digits, as `shasum -a 256` prints them;
// - digest-file-missing: a path that is not a file under Resources/, has a `.` or `..` component, or names no file;
// - digest-file-repeated: a file that has an entry already;
// - digest-differs: a file whose digest is not the one written for it, with the command that prints the right one;
// - digest-list-empty: a list with no entry at all.
//
// First it runs on a fixture list of deliberate mistakes, Scripts/fixtures/digests/CompiledDigests-violations.swift,
// whose entries name the files beside it, and on an empty list. Each fixture entry that must be reported has
// `// expect: <rule>` on the line where it starts; the check fails unless it reports exactly those, so a rule that
// stops catching its example fails the check.
//
// Prints one line per problem and exits with status 1 if there is any.

import CryptoKit
import Foundation

enum Rule: String, CaseIterable {
    case unreadable = "digest-entry-unreadable"
    case notHex = "digest-not-hex"
    case missing = "digest-file-missing"
    case repeated = "digest-file-repeated"
    case differs = "digest-differs"
    case empty = "digest-list-empty"
}

struct Finding: Hashable, Comparable {
    let line: Int
    let rule: Rule
    let message: String

    static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.line, lhs.rule.rawValue) < (rhs.line, rhs.rule.rawValue)
    }
}

/// One entry of a list: where it starts, and its two values.
struct Entry {
    let line: Int
    let file: String
    let sha256: String
}

/// The root of the repository: this script sits in its Scripts folder.
let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

/// The source with every comment replaced by spaces, so that a `CompiledDigest(` in a comment is not an entry. Text in
/// string literals stays; line breaks stay, so line numbers do not change.
func withoutComments(_ source: String) -> String {
    var result = ""
    var inString = false
    var inComment = false
    var previous: Character = " "
    for character in source {
        if character == "\n" {
            inComment = false
            inString = false
            result.append(character)
        } else if inComment {
            result.append(" ")
        } else if inString {
            if character == "\"", previous != "\\" {
                inString = false
            }
            result.append(character)
        } else if character == "/", previous == "/" {
            result.removeLast()
            result.append("  ")
            inComment = true
        } else {
            if character == "\"" {
                inString = true
            }
            result.append(character)
        }
        previous = inComment ? " " : character
    }
    return result
}

/// The entries of a list, and a finding for each `CompiledDigest(` that is not an entry the check can read.
func entries(in source: String) -> (entries: [Entry], findings: [Finding]) {
    let text = withoutComments(source)
    let pattern = #"^CompiledDigest\(\s*file:\s*"([^"\\\n]*)"\s*,\s*sha256:\s*"([^"\\\n]*)"\s*\)"#
    guard let regex = try? NSRegularExpression(pattern: pattern) else {
        print("The digest check's own pattern does not compile.")
        exit(1)
    }
    var entries: [Entry] = []
    var findings: [Finding] = []
    var searchStart = text.startIndex
    while let found = text.range(of: "CompiledDigest(", range: searchStart ..< text.endIndex) {
        let line = text[..<found.lowerBound].count(where: { $0 == "\n" }) + 1
        let rest = String(text[found.lowerBound...])
        let nsRest = rest as NSString
        if let match = regex.firstMatch(in: rest, range: NSRange(location: 0, length: nsRest.length)) {
            entries.append(Entry(
                line: line,
                file: nsRest.substring(with: match.range(at: 1)),
                sha256: nsRest.substring(with: match.range(at: 2))
            ))
        } else {
            findings.append(Finding(
                line: line,
                rule: .unreadable,
                message: "is not CompiledDigest(file: \"<path>\", sha256: \"<digest>\") with both values plain text"
            ))
        }
        searchStart = found.upperBound
    }
    return (entries, findings)
}

/// Whether a digest is written as `shasum -a 256` prints it: 64 lower-case hex digits.
func isHex(_ text: String) -> Bool {
    text.utf8.count == 64 && text.utf8.allSatisfy { (0x30 ... 0x39).contains($0) || (0x61 ... 0x66).contains($0) }
}

/// The lower-case hex SHA-256 digest of a file, or `nil` if the path is not a plain path under `folder` or names no
/// regular file.
func digest(of path: String, under folder: String) -> String? {
    let parts = path.split(separator: "/", omittingEmptySubsequences: false)
    guard path.hasPrefix(folder), !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else { return nil }
    let url = root.appending(path: path)
    var isFolder: ObjCBool = false
    guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), !isFolder.boolValue,
          let data = try? Data(contentsOf: url)
    else { return nil }
    return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

/// Every problem with a list whose files must be under `folder`.
func check(source: String, listName: String, folder: String) -> [Finding] {
    let (entries, unreadable) = entries(in: source)
    var findings = unreadable
    if entries.isEmpty, unreadable.isEmpty {
        findings.append(Finding(line: 1, rule: .empty, message: "lists no data file"))
    }
    var seen: Set<String> = []
    for entry in entries {
        guard let actual = digest(of: entry.file, under: folder) else {
            findings.append(Finding(
                line: entry.line,
                rule: .missing,
                message: "names \(entry.file), which is not a file under \(folder) written as a plain path"
            ))
            continue
        }
        guard seen.insert(entry.file).inserted else {
            findings.append(Finding(line: entry.line, rule: .repeated, message: "names \(entry.file) a second time"))
            continue
        }
        guard isHex(entry.sha256) else {
            findings.append(Finding(
                line: entry.line,
                rule: .notHex,
                message: "gives a digest that is not 64 lower-case hex digits; `shasum -a 256 \(entry.file)` prints it"
            ))
            continue
        }
        if actual != entry.sha256 {
            findings.append(Finding(
                line: entry.line,
                rule: .differs,
                message: "is not the digest of \(entry.file). If the change to the file is meant, "
                    + "`shasum -a 256 \(entry.file)` prints the right value: "
                    + "write it as this entry's sha256 in \(listName)"
            ))
        }
    }
    return findings.sorted()
}

/// The lines of the fixture that must be reported, and the rule for each: `// expect: ` followed by a rule's name. Any
/// other text there, such as the `<rule>` of the fixture's own header, is not an expectation; a misspelled rule shows
/// up as a report that was not expected.
func expectations(in source: String) -> Set<[String]> {
    var expected: Set<[String]> = []
    for (index, line) in source.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
        if let range = line.range(of: "// expect: ") {
            let name = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            if let rule = Rule(rawValue: name) {
                expected.insert([String(index + 1), rule.rawValue])
            }
        }
    }
    return expected
}

func read(_ path: String) -> String {
    guard let text = try? String(contentsOf: root.appending(path: path), encoding: .utf8) else {
        print("Cannot read \(path).")
        exit(1)
    }
    return text
}

// The fixtures first: the check must report exactly the deliberate mistakes.
let fixturePath = "Scripts/fixtures/digests/CompiledDigests-violations.swift"
let fixture = read(fixturePath)
let fixtureFindings = check(source: fixture, listName: fixturePath, folder: "Scripts/fixtures/digests/")
let reported = Set(fixtureFindings.map { [String($0.line), $0.rule.rawValue] })
let expected = expectations(in: fixture)
let emptyFindings = check(source: "enum Nothing {}\n", listName: "an empty list", folder: "Resources/")
guard reported == expected, emptyFindings.map(\.rule) == [.empty] else {
    print("The digest check does not catch its own deliberate mistakes in \(fixturePath).")
    for missed in expected.subtracting(reported).sorted(by: { $0.lexicographicallyPrecedes($1) }) {
        print("  not reported: line \(missed[0]), \(missed[1])")
    }
    for extra in reported.subtracting(expected).sorted(by: { $0.lexicographicallyPrecedes($1) }) {
        print("  reported but not expected: line \(extra[0]), \(extra[1])")
    }
    if emptyFindings.map(\.rule) != [.empty] {
        print("  an empty list was not reported as \(Rule.empty.rawValue)")
    }
    exit(1)
}

print("Caught every deliberate mistake in the digest fixtures.")

// Then the real list.
let listPath = "Packages/SightActors/Sources/SightActorsSessions/CompiledDigests.swift"
let list = read(listPath)
let findings = check(source: list, listName: listPath, folder: "Resources/")
for finding in findings {
    print("\(listPath):\(finding.line): \(finding.rule.rawValue): this entry \(finding.message)")
}

if !findings.isEmpty {
    exit(1)
}

print("Every bundled data file has the digest compiled in for it (\(entries(in: list).entries.count) in \(listPath)).")
