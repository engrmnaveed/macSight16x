// SPDX-License-Identifier: Apache-2.0

// Checks that every data file the app bundles has the SHA-256 digest compiled into the app for it
// (docs/engineering/architecture.md §11.1).
//
//     swift Scripts/check-digests.swift
//
// The list is Packages/SightActors/Sources/SightActorsSessions/CompiledDigests.swift, the one place a digest is
// written. Each entry there is `CompiledDigest(file: "<path from the repository's root>", sha256: "<digest>")`, both
// values plain text, in that order; spaces and line breaks between the parts do not matter, and comments (line
// comments, and block comments, which nest) are skipped. For each entry the check reads the file, computes its
// SHA-256 digest with CryptoKit, and reports:
//
// - digest-entry-unreadable: a mention of the name `CompiledDigest` that is not an entry written that way, such as
//   `CompiledDigest.init(`, `CompiledDigest (`, a typealias or a type annotation, so that it cannot be checked.
//   Comments, the inside of string literals and the type's own declaration (`struct CompiledDigest`) are not
//   mentions;
// - digest-not-hex: a digest that is not 64 lower-case hex digits, as `shasum -a 256` prints them;
// - digest-file-missing: a path that is not a file under Resources/, has a `.` or `..` component, or names no file;
// - digest-file-symlink: a file that is a symbolic link, or has one among the folders above it. What is hashed is then
//   not what the repository holds, and not necessarily what the build copies;
// - digest-file-repeated: a file that has an entry already;
// - digest-differs: a file whose digest is not the one written for it, with the command that prints the right one;
// - digest-list-empty: a list with no entry at all.
//
// And of project.yml, which says what the app bundles:
//
// - digest-file-unlisted: a file under Resources/Registry/ that project.yml bundles, by its own path, as part of a
//   folder it names or as part of a folder above it, and the list has no entry for, unless it is in the allow-list
//   `bundledWithoutEntry` below;
// - digest-file-symlink: as above, for a bundled file or a folder on its way.
//
// First it runs on fixtures of deliberate mistakes in Scripts/fixtures/digests/: a list,
// CompiledDigests-violations.swift, and a project file, project-violations.yml, both naming the files beside them, and
// on an empty list. Each fixture line that must be reported has `// expect: <rule>` (in the list) or
// `# expect: <rule>` (in the project file) on the line where the entry or path starts; the check fails unless it
// reports exactly those, so a rule that stops catching its example fails the check.
//
// Prints one line per problem and exits with status 1 if there is any.

// `swift` runs a script from a single file, so this one is longer than SwiftLint's file length limit.
// swiftlint:disable file_length

import CryptoKit
import Foundation

/// The data files that project.yml bundles from Resources/Registry/ and that have no entry in the list on purpose. This
/// is the one allow-list: every other file bundled from there needs an entry (architecture §11.1).
let bundledWithoutEntry: Set<String> = [
    // The public suffix list. Its digest is checked by its own reader, and it gets an entry in the list when that
    // reader lands.
    "Resources/Registry/public_suffix_list.dat",
]

enum Rule: String, CaseIterable {
    case unreadable = "digest-entry-unreadable"
    case notHex = "digest-not-hex"
    case missing = "digest-file-missing"
    case symlink = "digest-file-symlink"
    case repeated = "digest-file-repeated"
    case differs = "digest-differs"
    case unlisted = "digest-file-unlisted"
    case empty = "digest-list-empty"
}

struct Finding: Hashable, Comparable {
    /// The file the line is in, as a path from the repository's root, or a name for text that is not a file.
    let path: String
    let line: Int
    let rule: Rule
    let message: String

    static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.path, lhs.line, lhs.rule.rawValue) < (rhs.path, rhs.line, rhs.rule.rawValue)
    }
}

/// One entry of a list: where it starts, and its two values.
struct Entry {
    let line: Int
    let file: String
    let sha256: String
}

/// A list: what to call it in a report, and the files it has an entry for, as written.
struct Listing {
    let name: String
    let files: Set<String>
}

/// The root of the repository: this script sits in its Scripts folder.
let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

/// The source as characters, twice, with every line break kept so that line numbers do not change. In `code` every
/// comment is replaced by spaces: line comments, and block comments, which nest. In `skeleton`, the inside of every
/// string literal is replaced by spaces as well, so that the name `CompiledDigest` inside a string is not taken for a
/// use of the type. Raw strings (`#"…"#`) are not told from other strings: the list holds plain entries only.
struct SourceScan {
    private enum State {
        case code
        case lineComment
        case blockComment(depth: Int)
        case string
        case multilineString
    }

    private let characters: [Character]
    private var state = State.code
    private var index = 0
    private(set) var code: [Character] = []
    private(set) var skeleton: [Character] = []

    init(_ source: String) {
        characters = Array(source)
        while index < characters.count {
            step()
        }
    }

    /// Moves over `count` characters, keeping each in `code` and in `skeleton` as asked, or as a space. A line break is
    /// always kept.
    private mutating func take(_ count: Int, inCode: Bool, inSkeleton: Bool) {
        for _ in 0 ..< count {
            let character = characters[index]
            code.append(inCode || character.isNewline ? character : " ")
            skeleton.append(inSkeleton || character.isNewline ? character : " ")
            index += 1
        }
    }

    /// The character `offset` places on, if there is one.
    private func ahead(_ offset: Int) -> Character? {
        index + offset < characters.count ? characters[index + offset] : nil
    }

    private mutating func step() {
        switch state {
        case .code: stepInCode()
        case .lineComment: stepInLineComment()
        case let .blockComment(depth): stepInBlockComment(depth: depth)
        case .string: stepInString()
        case .multilineString: stepInMultilineString()
        }
    }

    private mutating func stepInCode() {
        let character = characters[index]
        if character == "/", ahead(1) == "/" {
            take(2, inCode: false, inSkeleton: false)
            state = .lineComment
        } else if character == "/", ahead(1) == "*" {
            take(2, inCode: false, inSkeleton: false)
            state = .blockComment(depth: 1)
        } else if character == "\"", ahead(1) == "\"", ahead(2) == "\"" {
            take(3, inCode: true, inSkeleton: true)
            state = .multilineString
        } else {
            take(1, inCode: true, inSkeleton: true)
            if character == "\"" {
                state = .string
            }
        }
    }

    private mutating func stepInLineComment() {
        if characters[index].isNewline {
            state = .code
        }
        take(1, inCode: false, inSkeleton: false)
    }

    private mutating func stepInBlockComment(depth: Int) {
        let character = characters[index]
        if character == "*", ahead(1) == "/" {
            take(2, inCode: false, inSkeleton: false)
            state = depth == 1 ? .code : .blockComment(depth: depth - 1)
        } else if character == "/", ahead(1) == "*" {
            take(2, inCode: false, inSkeleton: false)
            state = .blockComment(depth: depth + 1)
        } else {
            take(1, inCode: false, inSkeleton: false)
        }
    }

    private mutating func stepInString() {
        let character = characters[index]
        if character == "\\", let next = ahead(1), !next.isNewline {
            take(2, inCode: true, inSkeleton: false)
        } else if character == "\"" || character.isNewline {
            take(1, inCode: true, inSkeleton: true)
            state = .code
        } else {
            take(1, inCode: true, inSkeleton: false)
        }
    }

    private mutating func stepInMultilineString() {
        let character = characters[index]
        if character == "\\", ahead(1) != nil {
            take(2, inCode: true, inSkeleton: false)
        } else if character == "\"", ahead(1) == "\"", ahead(2) == "\"" {
            take(3, inCode: true, inSkeleton: true)
            state = .code
        } else {
            take(1, inCode: true, inSkeleton: false)
        }
    }
}

/// The name of the type a list's entries are made with.
let typeName = Array("CompiledDigest")

/// Whether a character can be part of a Swift name.
func isNameCharacter(_ character: Character?) -> Bool {
    guard let character else { return false }
    return character.isLetter || character.isNumber || character == "_"
}

/// The word that ends just before a position, past any white space, or an empty string.
func word(before position: Int, in characters: [Character]) -> String {
    var end = position
    while end > 0, characters[end - 1].isWhitespace {
        end -= 1
    }
    var start = end
    while start > 0, isNameCharacter(characters[start - 1]) {
        start -= 1
    }
    return String(characters[start ..< end])
}

/// Where the name of the type stands as a name of its own in the skeleton of a source: not as part of a longer name,
/// such as `CompiledDigests`.
func mentions(in skeleton: [Character]) -> [Int] {
    var positions: [Int] = []
    var index = 0
    while index + typeName.count <= skeleton.count {
        let end = index + typeName.count
        if skeleton[index ..< end].elementsEqual(typeName),
           !isNameCharacter(index > 0 ? skeleton[index - 1] : nil),
           !isNameCharacter(end < skeleton.count ? skeleton[end] : nil)
        {
            positions.append(index)
            index = end
        } else {
            index += 1
        }
    }
    return positions
}

/// The pattern of an entry, from the name of the type on: both values plain text, in order.
func entryPattern() -> NSRegularExpression {
    let pattern = #"^CompiledDigest\(\s*file:\s*"([^"\\\n]*)"\s*,\s*sha256:\s*"([^"\\\n]*)"\s*\)"#
    guard let regex = try? NSRegularExpression(pattern: pattern) else {
        print("The digest check's own pattern does not compile.")
        exit(1)
    }
    return regex
}

/// The entry that starts at a position of the code, or `nil` if what starts there is not written as an entry.
func entry(in code: [Character], at index: Int, line: Int, pattern: NSRegularExpression) -> Entry? {
    let rest = String(code[index...])
    let nsRest = rest as NSString
    guard let match = pattern.firstMatch(in: rest, range: NSRange(location: 0, length: nsRest.length)) else {
        return nil
    }
    return Entry(
        line: line,
        file: nsRest.substring(with: match.range(at: 1)),
        sha256: nsRest.substring(with: match.range(at: 2))
    )
}

/// The entries of a list, and a finding for each mention of the name `CompiledDigest` that is not an entry the check
/// can read. The type's own declaration is not a mention; neither is anything in a comment or a string.
func entries(in source: String, listName: String) -> (entries: [Entry], findings: [Finding]) {
    let scan = SourceScan(source)
    let pattern = entryPattern()
    var entries: [Entry] = []
    var findings: [Finding] = []
    for index in mentions(in: scan.skeleton) where word(before: index, in: scan.skeleton) != "struct" {
        let line = scan.code[..<index].count(where: \.isNewline) + 1
        let isCall = scan.skeleton[(index + typeName.count)...].first == "("
        if isCall, let found = entry(in: scan.code, at: index, line: line, pattern: pattern) {
            entries.append(found)
            continue
        }
        let message = isCall
            ? "this entry is not CompiledDigest(file: \"<path>\", sha256: \"<digest>\") with both values plain text"
            : "this mention of CompiledDigest is not an entry the check can read. Write every entry as "
            + "CompiledDigest(file: \"<path>\", sha256: \"<digest>\") with both values plain text, "
            + "and name the type nowhere else: no .init, no space before the parenthesis, "
            + "no typealias, no type annotation"
        findings.append(Finding(path: listName, line: line, rule: .unreadable, message: message))
    }
    return (entries, findings)
}

/// Whether a digest is written as `shasum -a 256` prints it: 64 lower-case hex digits.
func isHex(_ text: String) -> Bool {
    text.utf8.count == 64 && text.utf8.allSatisfy { (0x30 ... 0x39).contains($0) || (0x61 ... 0x66).contains($0) }
}

/// Whether a path is a plain path under `folder`: no empty part, and no `.` or `..` part.
func isPlainPath(_ path: String, under folder: String) -> Bool {
    let parts = path.split(separator: "/", omittingEmptySubsequences: false)
    return path.hasPrefix(folder) && !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." })
}

/// What a path from the repository's root is, without following a link at its end, or `nil` if there is nothing there.
func itemType(at path: String) -> FileAttributeType? {
    let attributes = try? FileManager.default.attributesOfItem(atPath: root.appending(path: path).path)
    return attributes?[.type] as? FileAttributeType
}

/// The first part of a plain path, from the repository's root down, that is a symbolic link (a link that leads nowhere
/// included), as a path from the root; `nil` if none is, or if the path is not a plain one.
func symbolicLink(in path: String) -> String? {
    guard isPlainPath(path, under: "") else { return nil }
    var walked = ""
    for part in path.split(separator: "/") {
        walked += (walked.isEmpty ? "" : "/") + part
        if itemType(at: walked) == .typeSymbolicLink {
            return walked
        }
    }
    return nil
}

/// The lower-case hex SHA-256 digest of a file, or `nil` if the path is not a plain path under `folder` or names no
/// regular file.
func digest(of path: String, under folder: String) -> String? {
    guard isPlainPath(path, under: folder) else { return nil }
    let url = root.appending(path: path)
    var isFolder: ObjCBool = false
    guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), !isFolder.boolValue,
          let data = try? Data(contentsOf: url)
    else { return nil }
    return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

/// The first thing wrong with an entry of a list whose files must be under `folder`, or `nil` if nothing is. `seen`
/// holds the files of the entries before it.
func problem(with entry: Entry, listName: String, folder: String, seen: inout Set<String>) -> Finding? {
    func finding(_ rule: Rule, _ message: String) -> Finding {
        Finding(path: listName, line: entry.line, rule: rule, message: message)
    }
    let file = entry.file
    if let link = symbolicLink(in: file) {
        return finding(.symlink, "this entry names \(file), which is or is under the symbolic link \(link)")
    }
    guard let actual = digest(of: file, under: folder) else {
        return finding(
            .missing,
            "this entry names \(file), which is not a file under \(folder) written as a plain path"
        )
    }
    guard seen.insert(file).inserted else {
        return finding(.repeated, "this entry names \(file) a second time")
    }
    guard isHex(entry.sha256) else {
        return finding(
            .notHex,
            "this entry gives a digest that is not 64 lower-case hex digits; `shasum -a 256 \(file)` prints it"
        )
    }
    guard actual == entry.sha256 else {
        return finding(
            .differs,
            "this entry is not the digest of \(file). If the change to the file is meant, "
                + "`shasum -a 256 \(file)` prints the right value: write it as this entry's sha256 in \(listName)"
        )
    }
    return nil
}

/// Every problem with a list whose files must be under `folder`.
func check(source: String, listName: String, folder: String) -> [Finding] {
    let (entries, unreadable) = entries(in: source, listName: listName)
    var findings = unreadable
    if entries.isEmpty, unreadable.isEmpty {
        findings.append(Finding(path: listName, line: 1, rule: .empty, message: "this list has no entry for any file"))
    }
    var seen: Set<String> = []
    for entry in entries {
        if let found = problem(with: entry, listName: listName, folder: folder, seen: &seen) {
            findings.append(found)
        }
    }
    return findings.sorted()
}

/// A line of a project file without its comment: `#` at the start of the line or after white space begins one.
func withoutComment(_ line: Substring) -> Substring {
    var previous: Character = " "
    for position in line.indices {
        if line[position] == "#", previous.isWhitespace {
            return line[..<position]
        }
        previous = line[position]
    }
    return line
}

/// The paths a project file names that are `folder`, are under it, or are a folder above it, and the line each is on.
/// A path may be written after `path:`, as a plain item of a list, or in a flow list; a leading `./` and a trailing `/`
/// do not matter.
func projectPaths(in project: String, under folder: String) -> [(line: Int, path: String)] {
    let folderWithoutSlash = String(folder.dropLast(folder.hasSuffix("/") ? 1 : 0))
    var found: [(line: Int, path: String)] = []
    for (offset, text) in project.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
        for token in withoutComment(text).split(whereSeparator: { " \t,[]{}:\"'".contains($0) }) {
            var path = String(token)
            while path.hasPrefix("./") {
                path.removeFirst(2)
            }
            while path.hasSuffix("/") {
                path.removeLast()
            }
            if path == folderWithoutSlash || path.hasPrefix(folder) || folder.hasPrefix(path + "/") {
                found.append((offset + 1, path))
            }
        }
    }
    return found
}

/// Every file a project path brings into the app: the path itself if it is not a folder, or every file in it, folders
/// searched through and names that start with a dot left out. A symbolic link is returned as it is, not followed.
func filesBundled(by path: String) -> [String] {
    guard itemType(at: path) == .typeDirectory else { return [path] }
    let names = (try? FileManager.default.contentsOfDirectory(atPath: root.appending(path: path).path)) ?? []
    return names.filter { !$0.hasPrefix(".") }.sorted().flatMap { filesBundled(by: path + "/" + $0) }
}

/// Every problem with what a project file bundles from `folder`: a file that is or sits under a symbolic link, and a
/// file that the list has no entry for, unless it is in `allowed`.
func checkBundled(project: String, projectName: String, listing: Listing, folder: String, allowed: Set<String>)
    -> [Finding]
{
    var findings: [Finding] = []
    for (line, path) in projectPaths(in: project, under: folder) {
        for file in filesBundled(by: path) where file.hasPrefix(folder) {
            if let link = symbolicLink(in: file) {
                findings.append(Finding(
                    path: projectName,
                    line: line,
                    rule: .symlink,
                    message: "this line bundles \(file), which is or is under the symbolic link \(link)"
                ))
            } else if !allowed.contains(file), !listing.files.contains(file) {
                findings.append(Finding(
                    path: projectName,
                    line: line,
                    rule: .unlisted,
                    message: "this line bundles \(file), which has no entry in \(listing.name). "
                        + "Add CompiledDigest(file: \"\(file)\", sha256: \"<digest>\"); "
                        + "`shasum -a 256 \(file)` prints the digest. "
                        + "A file whose digest another reader checks is named in bundledWithoutEntry "
                        + "in Scripts/check-digests.swift instead"
                ))
            }
        }
    }
    return findings.sorted()
}

/// The lines of a fixture that must be reported, and the rule for each: `marker` followed by a rule's name. Any other
/// text there, such as the `<rule>` of a fixture's own header, is not an expectation; a misspelled rule shows up as a
/// report that was not expected.
func expectations(in source: String, path: String, marker: String) -> Set<[String]> {
    var expected: Set<[String]> = []
    for (index, line) in source.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
        if let range = line.range(of: marker) {
            let name = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            if let rule = Rule(rawValue: name) {
                expected.insert([path, String(index + 1), rule.rawValue])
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

/// The list in a source, and the files it has an entry for.
func listing(of source: String, named name: String) -> Listing {
    Listing(name: name, files: Set(entries(in: source, listName: name).entries.map(\.file)))
}

// The fixtures first: the check must report exactly the deliberate mistakes.
let fixtureFolder = "Scripts/fixtures/digests/"
let fixturePath = fixtureFolder + "CompiledDigests-violations.swift"
let fixtureProjectPath = fixtureFolder + "project-violations.yml"
let fixture = read(fixturePath)
let fixtureProject = read(fixtureProjectPath)
let fixtureFindings = check(source: fixture, listName: fixturePath, folder: fixtureFolder)
    + checkBundled(
        project: fixtureProject,
        projectName: fixtureProjectPath,
        listing: listing(of: fixture, named: fixturePath),
        folder: fixtureFolder,
        allowed: [fixtureFolder + "allowed.txt"]
    )
let reported = Set(fixtureFindings.map { [$0.path, String($0.line), $0.rule.rawValue] })
let expected = expectations(in: fixture, path: fixturePath, marker: "// expect: ")
    .union(expectations(in: fixtureProject, path: fixtureProjectPath, marker: "# expect: "))
let emptyFindings = check(source: "enum Nothing {}\n", listName: "an empty list", folder: "Resources/")
// A folder above the one bundled from names every file in it, so a file with no entry is found there too.
let aboveFindings = checkBundled(
    project: "sources:\n  - Scripts/fixtures/digests # comment\n",
    projectName: "a project file",
    listing: Listing(name: "a list", files: []),
    folder: fixtureFolder + "folder/",
    allowed: []
)
guard reported == expected, emptyFindings.map(\.rule) == [.empty], aboveFindings.map(\.rule) == [.unlisted] else {
    print("The digest check does not catch its own deliberate mistakes in \(fixturePath) and \(fixtureProjectPath).")
    for missed in expected.subtracting(reported).sorted(by: { $0.lexicographicallyPrecedes($1) }) {
        print("  not reported: \(missed[0]) line \(missed[1]), \(missed[2])")
    }
    for extra in reported.subtracting(expected).sorted(by: { $0.lexicographicallyPrecedes($1) }) {
        print("  reported but not expected: \(extra[0]) line \(extra[1]), \(extra[2])")
    }
    if emptyFindings.map(\.rule) != [.empty] {
        print("  an empty list was not reported as \(Rule.empty.rawValue)")
    }
    if aboveFindings.map(\.rule) != [.unlisted] {
        print("  a folder above the bundled folder was not read as bundling a file with no entry")
    }
    exit(1)
}

print("Caught every deliberate mistake in the digest fixtures.")

// Then the real list, and what project.yml bundles.
let listPath = "Packages/SightActors/Sources/SightActorsSessions/CompiledDigests.swift"
let list = read(listPath)
let realListing = listing(of: list, named: listPath)
let findings = (check(source: list, listName: listPath, folder: "Resources/")
    + checkBundled(
        project: read("project.yml"),
        projectName: "project.yml",
        listing: realListing,
        folder: "Resources/Registry/",
        allowed: bundledWithoutEntry
    )).sorted()
for finding in findings {
    print("\(finding.path):\(finding.line): \(finding.rule.rawValue): \(finding.message)")
}

if !findings.isEmpty {
    exit(1)
}

print("Every bundled data file has the digest compiled in for it (\(realListing.files.count) in \(listPath)).")
