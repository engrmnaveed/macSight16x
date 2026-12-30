// SPDX-License-Identifier: Apache-2.0

// Checks that a code requirement is made in one place only, from fixed literals (docs/engineering/architecture.md
// §16.9, docs/engineering/actors-and-agents.md §3).
//
//     swift Scripts/check-signing.swift
//
// A requirement decides whether a signature's team and identifier can be trusted, so it is never built from anything
// read. In every Swift file of the folders that hold the repository's code (App, Extensions, Helper, Packages,
// Scripts, Tests), outside build folders and Scripts/fixtures, with comments taken out and a call's name looked for
// only outside string literals:
//
// - requirement-elsewhere: `SecRequirementCreateWithString` anywhere but the two places named in `places`;
// - requirement-not-literal: in one of those places, a use whose first argument is not exactly one that place must
//   pass: in the product, the literal `"anchor apple generic"` (who signed it can be trusted) or `"anchor apple"` (it
//   is Apple's own), with or without `as CFString`; in the probe, its constant `AppleAnchorCheck.requirementText`;
// - requirement-second-call: in one of those places, any use of a text after the first with it;
// - requirement-other-api: any other call that makes a requirement, or checks code against text, anywhere:
//   `SecRequirementCreateWithStringAndErrors`, `SecRequirementCreateWithData`, `SecRequirementCreateGroup`,
//   `SecTaskValidateForRequirement`, `SecCodeCopyDesignatedRequirement`.
//
// A validity check made against no requirement passes every valid signature, and one made without
// `kSecCSNoNetworkAccess` may check revocation and notarization online (hard rule 6). Outside Scripts/:
//
// - validity-elsewhere: `SecCodeCheckValidity`, `SecCodeCheckValidityWithErrors`, `SecStaticCodeCheckValidity` or
//   `SecStaticCodeCheckValidityWithErrors` anywhere but the product's place;
// - validity-unchecked: in the product's place, any of them other than the two in `allowedChecks`,
//   `SecCodeCheckValidity` for a running process and `SecStaticCodeCheckValidity` for an app on the disk, each named in
//   one of two forms: as the default of a parameter of its seam's type (`ValidityCall`, `FileValidityCall`), or called
//   with some code, exactly the flags it must have and a requirement that is not `nil`; a seam's type whose requirement
//   is optional; and a call of a seam's parameter (`checkValidity`, `checkFileValidity`) that does not pass exactly
//   those flags and a requirement that is not `nil`. The flags are `[.noNetworkAccess]` for a process. For an app they
//   are `[.noNetworkAccess, ownProgramOnly]` or `[.noNetworkAccess, strict]`, and never the first alone: that would
//   read every file that the app seals, and still not find what lies beside them;
// - validity-second-use: in the product's place, any use of either check after its first.
//
// The probe (Scripts/probe) is a developer tool that does not ship. It makes its one requirement from its constant,
// which its own tests hold to the same text (`SourceRulesTests`), so its call is the second place. It and the spikes
// are not held to the validity rules: the probe still checks validity against no requirement and with network access
// allowed, a follow-up of its own.
//
// What spelling cannot catch: a call named in a string and reached at run time (`dlsym`, `@_silgen_name`; the import
// rule refuses both in the live readers), a requirement variable that is not one made from a fixed text, which of the
// two texts a check is given, and flags or a requirement passed through a function the rule does not name. The live
// readers' tests hold the product's one check to each fixed requirement and the no-network flag, and read an ad hoc
// signed copy of a program as valid without Apple's anchor.
//
// First it runs on two fixture files of deliberate mistakes that are never built, one read as a file of no place and
// one as the product's place. Each line there that must be reported ends with `// expect: <rule>`; the check fails
// unless it reports exactly those lines. It also fails if a place it names does not exist, or holds no call with one of
// its texts, or if the product's place does not name the validity check.
//
// Prints one line per violation and exits with status 1 if there is any.

// `swift` runs a script from a single file, so the source cleaner here repeats check-imports.swift's, and the file is
// longer than SwiftLint's file length limit.
// swiftlint:disable file_length

import Foundation

enum Rule: String, CaseIterable {
    case elsewhere = "requirement-elsewhere"
    case notLiteral = "requirement-not-literal"
    case secondCall = "requirement-second-call"
    case otherAPI = "requirement-other-api"
    case validityElsewhere = "validity-elsewhere"
    case validityUnchecked = "validity-unchecked"
    case validitySecondUse = "validity-second-use"

    var message: String {
        switch self {
        case .elsewhere: "makes a code requirement outside the one file that may (AppleAnchorCheck.swift)"
        case .notLiteral:
            "makes a code requirement from something other than the fixed texts \"anchor apple generic\" and "
                + "\"anchor apple\""
        case .secondCall: "makes a code requirement from a text a second time; each is written once, at one call"
        case .otherAPI: "uses a call that makes a code requirement, or checks code against text; use AppleAnchorCheck"
        case .validityElsewhere: "checks a signature's validity outside the one file that may (AppleAnchorCheck.swift)"
        case .validityUnchecked:
            "checks validity in a way the rule does not allow: against no requirement, without the flag that keeps it "
                + "off the network, or through another call"
        case .validitySecondUse: "names the validity check a second time; it is made in one place"
        }
    }
}

/// A file that may make a requirement, and the texts it must pass, each at one call.
struct Place {
    let path: String
    /// Each call as it must read, from its name to the comma after the text. No two match one call.
    let patterns: [String]
}

/// A file's code without its comments, with the text of its strings and without it, scalar for scalar.
struct ReadCode {
    let kept: [Unicode.Scalar]
    let blanked: [Unicode.Scalar]

    /// The line that an offset is on.
    func line(_ offset: Int) -> Int {
        blanked[..<offset].count(where: { $0 == "\n" }) + 1
    }

    /// Whether the code from an offset on reads as a pattern does.
    func reads(_ pattern: String, at offset: Int) -> Bool {
        String(String.UnicodeScalarView(kept[offset...])).range(of: pattern, options: .regularExpression) != nil
    }

    /// Whether the code right before an offset does.
    func reads(_ pattern: String, before offset: Int) -> Bool {
        let before = String(String.UnicodeScalarView(kept[max(0, offset - 80) ..< offset]))
        return before.range(of: pattern, options: .regularExpression) != nil
    }

    /// Whether a name that stands at an offset is called there.
    func isCalled(_ name: String, at offset: Int) -> Bool {
        kept[(offset + name.unicodeScalars.count)...].first { !$0.properties.isWhitespace } == "("
    }
}

/// A validity check that the product's place may name once: of a running process, or of an app on the disk.
struct AllowedCheck {
    /// The system's call.
    let name: String
    /// The type of the code it checks.
    let code: String
    /// The type the call has as a value, and the parameter it is handed down as: the seam.
    let seam: String
    let parameter: String

    /// The flags, by their names, of which one must stand after the one that keeps the check off the network. With none
    /// here, that one stands alone.
    var oneMoreOf: [String] = []

    /// The arguments a validity check must be given: some code, the flag that keeps the check off the network with one
    /// of those that must stand beside it, and a requirement that is not `nil`.
    private var fixedArguments: String {
        let other = oneMoreOf.isEmpty ? "" : #",\s*(?:"# + oneMoreOf.joined(separator: "|") + #")\s*"#
        return #"\s*\(\s*\w+\s*,\s*\[\s*\.noNetworkAccess\s*"# + other + #"\]\s*,\s*(?!nil\b)\w+\s*\)"#
    }

    /// A direct call of the system's check.
    var directCall: String {
        #"\A"# + name + fixedArguments
    }

    /// What stands just before the system's call named as a value: a declaration of the seam's type.
    var seamDefault: String {
        #":\s*"# + seam + #"\s*=\s*\z"#
    }

    /// A declaration of the seam's type.
    var seamDeclaration: String {
        #"\Atypealias\s+"# + seam + #"\b"#
    }

    /// What that declaration has to be: the requirement is not optional.
    var seamType: String {
        #"\Atypealias\s+"# + seam + #"\s*=\s*\(\s*"# + code + #"\s*,\s*SecCSFlags\s*,\s*SecRequirement\s*\)\s*->"#
    }

    /// A call of the seam.
    var seamCall: String {
        #"\A"# + parameter + fixedArguments
    }
}

enum SigningCheck {
    static let call = "SecRequirementCreateWithString"
    static let otherCalls = [
        "SecRequirementCreateWithStringAndErrors", "SecRequirementCreateWithData", "SecRequirementCreateGroup",
        "SecTaskValidateForRequirement", "SecCodeCopyDesignatedRequirement",
    ]

    static let product = Place(
        path: "Packages/SightSampling/Sources/SightSamplingLive/AppleAnchorCheck.swift",
        patterns: [
            #"\ASecRequirementCreateWithString\s*\(\s*"anchor apple generic"\s*(?:as\s+CFString\s*)?,"#,
            #"\ASecRequirementCreateWithString\s*\(\s*"anchor apple"\s*(?:as\s+CFString\s*)?,"#,
        ]
    )
    static let probe = Place(
        path: "Scripts/probe/Sources/ProbeKit/LiveSystem.swift",
        patterns: [
            #"\ASecRequirementCreateWithString\s*\(\s*AppleAnchorCheck\.requirementText\s+as\s+CFString\s*,"#,
        ]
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

    /// The calls that check a signature's validity.
    static let validityCalls = [
        "SecCodeCheckValidity", "SecCodeCheckValidityWithErrors", "SecStaticCodeCheckValidity",
        "SecStaticCodeCheckValidityWithErrors",
    ]
    /// The two checks that the product's place may name.
    static let allowedChecks = [
        AllowedCheck(name: "SecCodeCheckValidity", code: "SecCode", seam: "ValidityCall", parameter: "checkValidity"),
        AllowedCheck(
            name: "SecStaticCodeCheckValidity", code: "SecStaticCode", seam: "FileValidityCall",
            parameter: "checkFileValidity", oneMoreOf: ["ownProgramOnly", "strict"]
        ),
    ]

    /// Every finding in one file's text, read as `place` (or as a file of no place), by line. The validity rules apply
    /// where `checksValidity`: everywhere but the developer tools under Scripts/.
    static func findings(in text: String, place: Place?, checksValidity: Bool = true) -> [(line: Int, rule: Rule)] {
        let kept = Array(SourceCleaner.clean(text, keepingStrings: true).unicodeScalars)
        let blanked = Array(SourceCleaner.clean(text, keepingStrings: false).unicodeScalars)
        guard kept.count == blanked.count else { return [(1, .notLiteral)] }
        var found: [(line: Int, rule: Rule)] = []
        var used: Set<Int> = []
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
                let rest = String(String.UnicodeScalarView(kept[offset...]))
                if let text = pattern(of: place, startingIn: rest) {
                    if !used.insert(text).inserted {
                        found.append((line, .secondCall))
                    }
                } else {
                    found.append((line, .notLiteral))
                }
            }
        }
        if checksValidity {
            let code = ReadCode(kept: kept, blanked: blanked)
            found += validityFindings(in: code, isProduct: place?.path == product.path)
        }
        return found.sorted { ($0.line, $0.rule.rawValue) < ($1.line, $1.rule.rawValue) }
    }

    /// Which of a place's calls the code starts with, or `nil` for none.
    static func pattern(of place: Place, startingIn code: String) -> Int? {
        place.patterns.firstIndex { code.range(of: $0, options: .regularExpression) != nil }
    }

    /// The validity rules: each of the two checks is named only in the product's place, and there once, either as the
    /// default of a parameter of its seam's type, whose requirement is not optional, or as a direct call with the
    /// no-network flag and a requirement; there the seam's type is that type, and every call of the seam passes the
    /// flag and a requirement.
    static func validityFindings(in code: ReadCode, isProduct: Bool) -> [(line: Int, rule: Rule)] {
        var found: [(line: Int, rule: Rule)] = []
        for name in validityCalls {
            let allowed = allowedChecks.first { $0.name == name }
            for (use, offset) in occurrences(of: name, in: code.blanked).enumerated() {
                guard isProduct else {
                    found.append((code.line(offset), .validityElsewhere))
                    continue
                }
                guard let allowed else {
                    found.append((code.line(offset), .validityUnchecked))
                    continue
                }
                let asDefault = !code.isCalled(name, at: offset) && code.reads(allowed.seamDefault, before: offset)
                if !asDefault, !code.reads(allowed.directCall, at: offset) {
                    found.append((code.line(offset), .validityUnchecked))
                } else if use > 0 {
                    found.append((code.line(offset), .validitySecondUse))
                }
            }
        }
        return isProduct ? found + allowedChecks.flatMap { seamFindings(of: $0, in: code) } : found
    }

    /// Where a check's seam is declared as another type, or called in another way, than the rule allows.
    static func seamFindings(of check: AllowedCheck, in code: ReadCode) -> [(line: Int, rule: Rule)] {
        let declared = occurrences(of: "typealias", in: code.blanked).filter { offset in
            code.reads(check.seamDeclaration, at: offset) && !code.reads(check.seamType, at: offset)
        }
        let called = occurrences(of: check.parameter, in: code.blanked).filter { offset in
            code.isCalled(check.parameter, at: offset) && !code.reads(check.seamCall, at: offset)
        }
        return (declared + called).map { (code.line($0), .validityUnchecked) }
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

    /// Whether a file is held to the validity rules: every file but the developer tools under Scripts/, which do not
    /// ship.
    static func checksValidity(_ path: String) -> Bool {
        !path.hasPrefix("Scripts/")
    }

    /// Checks that the rules report exactly the marked lines of the two fixtures, and that the validity rules hold the
    /// product's place and not the probe.
    static func selfTest(root: URL) -> [String] {
        var errors: [String] = []
        if !checksValidity(product.path) || checksValidity(probe.path) {
            errors.append("Scripts/check-signing.swift: error: the validity rules must hold the product, not the probe")
        }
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
            let elsewhere: [Rule] = [.elsewhere, .otherAPI, .validityElsewhere]
            if place == nil, !rules.isSuperset(of: elsewhere.map(\.rawValue)) {
                errors.append("\(fixture): error: the fixture must show a requirement made elsewhere, another call, "
                    + "and a validity check elsewhere")
            }
            let inPlace: [Rule] = [.notLiteral, .secondCall, .validityUnchecked, .validitySecondUse]
            if place != nil, !rules.isSuperset(of: inPlace.map(\.rawValue)) {
                errors.append("\(fixture): error: the fixture must show a call that is not the literal, a second, "
                    + "a validity check the rule does not allow, and a second")
            }
        }
        return errors
    }

    static func run(root: URL) -> [String] {
        var errors = selfTest(root: root)
        var texts: [String: Set<Int>] = [:]
        var validityUses = 0
        for path in swiftFiles(root: root) {
            guard let text = try? String(contentsOf: root.appending(path: path), encoding: .utf8) else {
                errors.append("\(path): error: could not read the file")
                continue
            }
            let place = places.first { $0.path == path }
            let code = Array(SourceCleaner.clean(text, keepingStrings: false).unicodeScalars)
            if let place {
                let kept = Array(SourceCleaner.clean(text, keepingStrings: true).unicodeScalars)
                texts[path] = Set(occurrences(of: call, in: code).compactMap {
                    pattern(of: place, startingIn: String(String.UnicodeScalarView(kept[$0...])))
                })
            }
            if path == product.path {
                validityUses = allowedChecks.count { !occurrences(of: $0.name, in: code).isEmpty }
            }
            for finding in findings(in: text, place: place, checksValidity: checksValidity(path)) {
                errors.append("\(path):\(finding.line): error: [\(finding.rule.rawValue)] \(finding.rule.message)")
            }
        }
        for place in places where texts[place.path, default: []].count != place.patterns.count {
            errors.append("\(place.path): error: this place must exist and make a requirement from each of its texts; "
                + "the check names them")
        }
        if validityUses != allowedChecks.count {
            errors.append("\(product.path): error: this place must name both validity checks; the check names them")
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
    print("A code requirement is made in one place, from the fixed texts.")
} else {
    print("\(errors.count) signing rule violation(s). The rule is in docs/engineering/architecture.md §16.9.")
    exit(1)
}
