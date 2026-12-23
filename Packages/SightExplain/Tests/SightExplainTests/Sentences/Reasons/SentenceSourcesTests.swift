// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightExplain
import Testing

/// Where each sentence of the reasons, the signals, the detail and the hold prompt comes from, held against the
/// documents it says it comes from: the copy guide, policy-engine §4's "Sentence shown" column, the screen spec's C1,
/// or none (a proposal), and against the lists in `docs/engineering/views.md` §12.9 and §12.11 that say so. Changing a
/// sentence in one of them, or adding a sentence that no list names, fails here.
///
/// Each key of these words is in exactly one list: `guide` for a sentence the guide has, `§4` for one policy-engine §4
/// has that the guide does not, `C1` for one of the hold prompt's that only C1 has, `proposal` for every other. A
/// guide sentence is a whole string the guide quotes, holds in a table cell or lists between middle dots, or one of
/// its sentences; a §4 sentence is a whole cell of §4's column, with its `{amount}` and `{n}` standing for the values;
/// a C1 sentence is a whole string C1 quotes. A proposal is a whole string of none.
struct SentenceSourcesTests {
    enum Source: String, CaseIterable {
        case guide
        case policy = "§4"
        case frame = "C1"
        case proposal
    }

    /// One key, which list it is in, and the arguments that make its words the document's.
    struct Row {
        let id: String
        let source: Source
        /// For a sentence of the guide or §4: the values the document writes (`{n}` where it writes a placeholder).
        let documentArguments: [String]

        init(_ id: String, _ source: Source, _ documentArguments: [String] = []) {
            self.id = id
            self.source = source
            self.documentArguments = documentArguments
        }
    }

    /// Every key of these words by its name, with the key itself.
    static var keys: [(id: String, key: any WordsKey)] {
        var all: [(id: String, key: any WordsKey)] = []
        all += ReasonKey.allCases.map { (id: "ReasonKey.\($0)", key: $0 as any WordsKey) }
        all += SignalKey.allCases.map { (id: "SignalKey.\($0)", key: $0 as any WordsKey) }
        all += DecisionKey.allCases.map { (id: "DecisionKey.\($0)", key: $0 as any WordsKey) }
        all += NounKey.allCases.map { (id: "NounKey.\($0)", key: $0 as any WordsKey) }
        all += StrengthKey.allCases.map { (id: "StrengthKey.\($0)", key: $0 as any WordsKey) }
        all.append((id: "AnswerKey.outsideScope", key: AnswerKey.outsideScope))
        return all + holdKeys
    }

    /// The sources, by key. A sentence the guide has is in the guide's list even where §4 has it too.
    static let rows: [Row] = [
        Row("SignalKey.newForMac", .guide),
        Row("SignalKey.onlyClaimedName", .guide),
        // The guide's voice (§1): "New for this agent", never "suspicious"; §4 has it too.
        Row("SignalKey.newForActor", .guide, ["this agent"]),
        Row("SignalKey.uploadMoreThanUsual", .guide, ["1.2 MB", "this agent"]),
        Row("SignalKey.readEarlier", .guide, ["12 seconds", "your AWS credentials file"]),
        Row("AnswerKey.outsideScope", .guide),
        Row("StrengthKey.strong", .guide),
        Row("StrengthKey.medium", .guide),
        Row("StrengthKey.light", .guide),
        Row("SignalKey.movesDataOut", .policy),
        Row("SignalKey.bareAddress", .policy),
        Row("SignalKey.notRecognized", .policy),
        Row("SignalKey.unusualPort", .policy, ["{port}"]),
        Row("SignalKey.manyDevices", .policy, ["{n}"]),
        Row("SignalKey.away", .policy),
    ] + holdRows

    /// The source of a key: listed above, or a proposal.
    static func source(of id: String) -> Source {
        rows.first { $0.id == id }?.source ?? .proposal
    }

    // MARK: Reading the documents

    /// The guide's sentences: what it quotes, what its tables hold in a cell and what two of its lines list
    /// (`guideLists`), and each sentence of those.
    static func guideSentences() throws -> Set<String> {
        let text = try #require(String(validating: Repository.bytes("docs/design/copy-guide.md"), as: UTF8.self))
        var whole: [String] = text.matches(of: /"([^"\n]+)"/).map { String($0.output.1) }
        for line in text.components(separatedBy: "\n") where line.hasPrefix("|") {
            let cells = line.split(separator: "|", omittingEmptySubsequences: true)
            whole += cells.map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "`", with: "") }
        }
        whole += try guideLists()
        var all = Set(whole)
        for string in whole {
            for sentence in sentences(of: string) {
                all.insert(sentence)
            }
        }
        return all
    }

    /// The sentences of a string, each with its final stop: "A b. C d." gives "A b." and "C d.".
    static func sentences(of string: String) -> [String] {
        var found: [String] = []
        var current = ""
        let characters = Array(string)
        for (index, character) in characters.enumerated() {
            current.append(character)
            if character == ".", index + 1 == characters.count || characters[index + 1] == " " {
                found.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            }
        }
        return found
    }

    /// What §4's "Sentence shown" column says, for the rows that say one in quotation marks.
    static func policySentences() throws -> Set<String> {
        let bytes = Repository.bytes("docs/engineering/policy-engine.md")
        let text = try #require(String(validating: bytes, as: UTF8.self))
        let lines = text.components(separatedBy: "\n")
        let start = try #require(lines.firstIndex { $0.hasPrefix("## 4. Signals and scoring") })
        let table = lines[start...].drop { !$0.hasPrefix("|") }.prefix { $0.hasPrefix("|") }.dropFirst(2)
        var cells: Set<String> = []
        for line in table {
            let columns = line.split(separator: "|", omittingEmptySubsequences: false)
            guard columns.count >= 4 else { continue }
            let last = columns[3].trimmingCharacters(in: .whitespaces)
            guard last.hasPrefix("\""), last.hasSuffix("\""), last.count > 2 else { continue }
            cells.insert(String(last.dropFirst().dropLast()))
        }
        return cells
    }

    struct DocumentedRow {
        let id: String
        let words: String
        let source: String
    }

    /// The rows of the tables in `views.md` §12.9 and §12.11: a key, its words with `{…}` where a value goes, and its
    /// source.
    static func documentedRows() throws -> [DocumentedRow] {
        let text = try #require(String(validating: Repository.bytes("docs/engineering/views.md"), as: UTF8.self))
        let lines = text.components(separatedBy: "\n")
        let start = try #require(lines.firstIndex { $0.hasPrefix("### 12.9 ") })
        let end = try #require(lines[(start + 1)...].firstIndex { $0.hasPrefix("## ") })
        return lines[start ..< end].compactMap { raw in
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("| `") else { return nil }
            let cells = line.split(separator: "|", omittingEmptySubsequences: false).dropFirst().dropLast()
                .map { $0.trimmingCharacters(in: .whitespaces) }
            guard cells.count == 3 else { return nil }
            return DocumentedRow(
                id: cells[0].replacingOccurrences(of: "`", with: ""),
                words: cells[1],
                source: cells[2]
            )
        }
    }

    /// Words with the places of values written as one mark: `%@` in a key, `{…}` in a document.
    static func normalized(_ words: String) -> String {
        var result = words.replacingOccurrences(of: "%@", with: "§")
        while let open = result.firstIndex(of: "{"), let close = result[open...].firstIndex(of: "}") {
            result.replaceSubrange(open ... close, with: "§")
        }
        return result
    }

    /// Whether a string is the words, with each value's place standing for a value: any text that is not a clause
    /// (it holds no comma and space), so "Upload: § to a new service" is not "Upload: 1.2 MB, more than … a service".
    static func matches(_ words: String, _ string: String) -> Bool {
        let parts = normalized(words).components(separatedBy: "§")
        guard parts.count > 1 else { return words == string }
        guard string.hasPrefix(parts[0]), string.hasSuffix(parts[parts.count - 1]) else { return false }
        var rest = string.dropFirst(parts[0].count).dropLast(parts[parts.count - 1].count)
        for part in parts.dropFirst().dropLast() {
            guard let range = rest.range(of: part), !rest[..<range.lowerBound].contains(", ") else { return false }
            rest = rest[range.upperBound...]
        }
        return !rest.contains(", ")
    }

    /// The key's words as the document writes them: the key's English text with its values' places.
    static func template(_ key: any WordsKey) -> String {
        key.resource("A", "B", "C", "D").key
    }

    static func instantiated(_ key: any WordsKey, _ arguments: [String]) -> String {
        let padded = arguments + Array(repeating: "", count: max(0, 4 - arguments.count))
        return key.text(padded[0], padded[1], padded[2], padded[3])
    }

    // MARK: The properties

    @Test func `every key of the words is in the table, once, and the table names no other`() throws {
        let documented = try Self.documentedRows()
        let ids = Self.keys.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(documented.count == ids.count, "\(documented.count) rows for \(ids.count) keys")
        #expect(Set(documented.map(\.id)) == Set(ids))
        #expect(Set(documented.map(\.id)).count == documented.count)
    }

    @Test func `each row of the table says the key's words and its source`() throws {
        let documented = try Self.documentedRows()
        for (id, key) in Self.keys {
            let row = try #require(documented.first { $0.id == id }, "no row for \(id)")
            #expect(Self.normalized(row.words) == Self.normalized(Self.template(key)), "\(id): \(row.words)")
            #expect(row.source == Self.source(of: id).rawValue, "\(id) is \(row.source)")
        }
    }

    @Test func `every row of the sources names a key`() {
        let ids = Set(Self.keys.map(\.id))
        for row in Self.rows {
            #expect(ids.contains(row.id), "\(row.id)")
        }
        #expect(Set(Self.rows.map(\.id)).count == Self.rows.count)
    }

    @Test func `a sentence of the guide is one the guide has, word for word`() throws {
        let guide = try Self.guideSentences()
        for row in Self.rows where row.source == .guide {
            let key = try #require(Self.keys.first { $0.id == row.id }?.key)
            let words = Self.instantiated(key, row.documentArguments)
            if row.id.hasPrefix("StrengthKey.") {
                // The guide names the three strengths in bold (§5, "Signal strength").
                let bytes = Repository.bytes("docs/design/copy-guide.md")
                let text = try #require(String(validating: bytes, as: UTF8.self))
                #expect(text.contains("**\(words)**"), "\(row.id)")
            } else {
                #expect(guide.contains(words), "\(row.id): \(words)")
            }
        }
    }

    @Test func `a sentence of section 4 is a cell of section 4's column, and the guide does not have it`() throws {
        let policy = try Self.policySentences()
        let guide = try Self.guideSentences()
        #expect(policy.count >= 8, "§4's column was not read")
        for row in Self.rows where row.source == .policy {
            let key = try #require(Self.keys.first { $0.id == row.id }?.key)
            let words = Self.instantiated(key, row.documentArguments)
            #expect(policy.contains(words), "\(row.id): \(words)")
            #expect(!guide.contains(words), "\(row.id) is the guide's: \(words)")
        }
    }

    @Test func `a sentence of C1 is one it quotes, and the guide does not have it`() throws {
        let frame = try Self.frameSentences()
        let guide = try Self.guideSentences()
        for row in Self.rows where row.source == .frame {
            let key = try #require(Self.keys.first { $0.id == row.id }?.key)
            let words = Self.instantiated(key, row.documentArguments)
            #expect(frame.contains(words), "\(row.id): \(words)")
            #expect(!guide.contains(words), "\(row.id) is the guide's: \(words)")
        }
    }

    /// A proposal is a whole string of no document: no sentence is said to be new that one of them has.
    @Test func `a proposal is a whole string of neither the guide, section 4 nor C1`() throws {
        let guide = try Self.guideSentences()
        let policy = try Self.policySentences()
        let frame = try Self.frameSentences()
        var checked = 0
        for (id, key) in Self.keys where Self.source(of: id) == .proposal {
            let template = Self.template(key)
            for string in guide.union(policy).union(frame) {
                #expect(!Self.matches(template, string), "\(id) is a whole string of a document: \(string)")
            }
            checked += 1
        }
        #expect(checked > 40)
    }

    /// "New for this agent" is the guide's (§1, the voice) and §4's; "New for this bot" and the others are the same key
    /// with another actor, which the guide and §4 do not have, so they are proposals, and §12.9 says so.
    @Test func `only the agent's form of a sentence about the actor is the guide's, the others are proposals`() throws {
        let guide = try Self.guideSentences()
        let policy = try Self.policySentences()
        let kinds: [Subject.Kind] = [.agent, .bot, .app, .system, .program]
        for kind in kinds {
            let actor = NounKey.words(for: kind)
            let new = SignalKey.newForActor.text(actor)
            let upload = SignalKey.uploadMoreThanUsual.text("1.2 MB", actor)
            #expect(new == "New for \(actor)")
            let isAgent = kind == .agent
            #expect(guide.contains(new) == isAgent, "\(new)")
            #expect(guide.contains(upload) == isAgent, "\(upload)")
            #expect(isAgent || !policy.contains(new), "\(new)")
        }
        let text = try #require(String(validating: Repository.bytes("docs/engineering/views.md"), as: UTF8.self))
        #expect(text.contains("the forms for a bot, an app, a program and macOS are proposals"))
    }

    @Test func `each source is used, and every key is in one`() {
        let all = Self.keys.map { Self.source(of: $0.id) }
        for source in Source.allCases {
            #expect(all.contains(source), "\(source)")
        }
        #expect(all.count == Self.keys.count)
    }
}
