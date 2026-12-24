// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightExplain
import Testing

/// Every string a sentence is built from is looked up where `GlanceStatusText`'s are, keyed by its English text, so
/// that the String Catalog M1-22 makes for this package cannot leave a sentence's key out without a test failing.
struct WordsKeyTests {
    /// Every key of every kind.
    struct Key: Sendable, CustomTestStringConvertible {
        let key: any WordsKey

        static let all: [Key] = [
            SentenceKey.allCases.map { Key(key: $0) },
            PhraseKey.allCases.map { Key(key: $0) },
            ActorPhraseKey.allCases.map { Key(key: $0) },
            ConnectionPhrase.allCases.map { Key(key: $0) },
            JoinPhrase.allCases.map { Key(key: $0) },
            ClaimKey.allCases.map { Key(key: $0) },
            FlowingKey.allCases.map { Key(key: $0) },
            ConnectedKey.allCases.map { Key(key: $0) },
            FlowingRowKey.allCases.map { Key(key: $0) },
            HeldKey.allCases.map { Key(key: $0) },
            HeldRowKey.allCases.map { Key(key: $0) },
            InspectKey.allCases.map { Key(key: $0) },
            AnswerKey.allCases.map { Key(key: $0) },
            NeutralKey.allCases.map { Key(key: $0) },
            NeutralRowKey.allCases.map { Key(key: $0) },
            NotKeptKey.allCases.map { Key(key: $0) },
            NotKeptHeldKey.allCases.map { Key(key: $0) },
            CountPhrase.allCases.map { Key(key: $0) },
            WhenPhrase.allCases.map { Key(key: $0) },
            RowKey.allCases.map { Key(key: $0) },
            LedgerKey.allCases.map { Key(key: $0) },
            LedgerGroupKey.allCases.map { Key(key: $0) },
            LedgerSummaryKey.allCases.map { Key(key: $0) },
            LedgerFoldKey.allCases.map { Key(key: $0) },
            LedgerRestKey.allCases.map { Key(key: $0) },
            LedgerNoticeKey.allCases.map { Key(key: $0) },
            GlanceNoticeKey.allCases.map { Key(key: $0) },
            SensitivePhrase.allCases.map { Key(key: $0) },
            ExposureKey.allCases.map { Key(key: $0) },
            PermissionKey.allCases.map { Key(key: $0) },
            PermissionPhrase.allCases.map { Key(key: $0) },
            SummaryKey.allCases.map { Key(key: $0) },
            StatusKey.allCases.map { Key(key: $0) },
            StatusItemKey.allCases.map { Key(key: $0) },
            AgentStatusKey.allCases.map { Key(key: $0) },
            AgentRowKey.allCases.map { Key(key: $0) },
            PossibleAgentKey.allCases.map { Key(key: $0) },
            AgentsNoticeKey.allCases.map { Key(key: $0) },
            AgentsListKey.allCases.map { Key(key: $0) },
            SessionKey.allCases.map { Key(key: $0) },
            SessionSeenKey.allCases.map { Key(key: $0) },
            UnkeptPlacesKey.allCases.map { Key(key: $0) },
            ActiveRunKey.allCases.map { Key(key: $0) },
            LookedRunKey.allCases.map { Key(key: $0) },
            AlsoOnlineKey.allCases.map { Key(key: $0) },
            ReasonKey.allCases.map { Key(key: $0) },
            SignalKey.allCases.map { Key(key: $0) },
            NounKey.allCases.map { Key(key: $0) },
            StrengthKey.allCases.map { Key(key: $0) },
            DecisionKey.allCases.map { Key(key: $0) },
            InspectorLabelKey.allCases.map { Key(key: $0) },
            InspectorKey.allCases.map { Key(key: $0) },
            SignerKey.allCases.map { Key(key: $0) },
            CategoryWord.allCases.map { Key(key: $0) },
            InspectorHelpKey.allCases.map { Key(key: $0) },
            HoldPromptKey.allCases.map { Key(key: $0) },
            HoldPhrase.allCases.map { Key(key: $0) },
            HoldAnswerKey.allCases.map { Key(key: $0) },
            HoldLimitKey.allCases.map { Key(key: $0) },
            HoldNoticeKey.allCases.map { Key(key: $0) },
            BrowserListKey.allCases.map { Key(key: $0) },
        ].flatMap(\.self)

        func resource(_ arguments: [String]) -> LocalizedStringResource {
            key.resource(arguments[0], arguments[1], arguments[2], arguments[3])
        }

        func text(_ arguments: [String]) -> String {
            key.text(arguments[0], arguments[1], arguments[2], arguments[3])
        }

        var testDescription: String {
            resource(["A", "B", "C", "D"]).key
        }
    }

    /// `GlanceStatusText`'s keys, as `String(localized:)` makes them from its literals.
    static let glanceKeys = ["Vitals are live.", "This Mac is offline.", "%@, vitals only", "%@, demo mode"]

    /// Every key of the sentences' words.
    static var sentenceKeys: [String] {
        Key.all.map { $0.resource(["A", "B", "C", "D"]).key }
    }

    /// Text that no table holds, given as the value to return when a key is not found.
    static let missing = "\u{1}not found\u{1}"

    static func isFound(_ key: String, in bundle: Bundle) -> Bool {
        bundle.localizedString(forKey: key, value: missing, table: nil) != missing
    }

    /// The keys a bundle's default table leaves out, once it holds any of `GlanceStatusText`'s: theirs and the
    /// sentences' alike. None while it holds none of them, as today, when no table holds any.
    static func missingKeys(in bundle: Bundle) -> [String] {
        guard glanceKeys.contains(where: { isFound($0, in: bundle) }) else { return [] }
        return (glanceKeys + sentenceKeys).filter { !isFound($0, in: bundle) }
    }

    /// A bundle in a folder of its own whose English table holds `keys`, for as long as `body` runs.
    static func withBundle(holding keys: [String], _ body: (Bundle) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "SightExplainTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let table = folder.appending(path: "Words.bundle/en.lproj")
        try FileManager.default.createDirectory(at: table, withIntermediateDirectories: true)
        let lines = keys.map { key in
            let quoted = key.replacingOccurrences(of: "\"", with: "\\\"")
            return "\"\(quoted)\" = \"\(quoted)\";\n"
        }
        try lines.joined().write(to: table.appending(path: "Localizable.strings"), atomically: true, encoding: .utf8)
        let bundle = try #require(Bundle(url: folder.appending(path: "Words.bundle")))
        try body(bundle)
    }

    static func url(of bundle: LocalizedStringResource.BundleDescription) -> URL? {
        switch bundle {
        case .main: Bundle.main.bundleURL
        case let .atURL(url): url
        case let .forClass(type): Bundle(for: type).bundleURL
        @unknown default: nil
        }
    }

    @Test func `words are looked up in the main bundle while the package has no resources`() {
        #expect(SentenceKey.lookupBundle.bundleURL == Bundle.main.bundleURL)
    }

    @Test func `every kind shares one place to look words up`() {
        #expect(SentenceKey.lookupBundle.bundleURL == PhraseKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == ActorPhraseKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == ConnectionPhrase.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == JoinPhrase.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == ClaimKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == FlowingKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == ConnectedKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == FlowingRowKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == HeldKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == HeldRowKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == InspectKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == AnswerKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == NeutralKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == NeutralRowKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == NotKeptKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == NotKeptHeldKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == CountPhrase.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == WhenPhrase.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == LedgerKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == LedgerGroupKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == LedgerSummaryKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == LedgerFoldKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == LedgerRestKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == SensitivePhrase.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == ExposureKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == PermissionKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == PermissionPhrase.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == SummaryKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == StatusKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == AgentStatusKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == AgentRowKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == PossibleAgentKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == AgentsNoticeKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == AgentsListKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == SessionKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == ReasonKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == SignalKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == NounKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == StrengthKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == DecisionKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == InspectorLabelKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == InspectorKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == SignerKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == CategoryWord.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == InspectorHelpKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == HoldPromptKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == HoldPhrase.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == HoldAnswerKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == HoldLimitKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == HoldNoticeKey.lookupBundle.bundleURL)
    }

    @Test(arguments: Key.all)
    func `a key is declared for the bundle and table it is looked up in`(_ key: Key) {
        let resource = key.resource(["A", "B", "C", "D"])
        #expect(resource.table == nil)
        #expect(Self.url(of: resource.bundle) == SentenceKey.lookupBundle.bundleURL)
    }

    /// Today no table holds any of them. Once a catalog holds `GlanceStatusText`'s keys, it must hold every one of
    /// these too.
    @Test func `every key is found where GlanceStatusText's are`() {
        #expect(Self.missingKeys(in: SentenceKey.lookupBundle) == [])
    }

    @Test func `the check fails for a table that holds GlanceStatusText's keys and not the sentences'`() throws {
        try Self.withBundle(holding: Self.glanceKeys) { bundle in
            #expect(Self.missingKeys(in: bundle) == Self.sentenceKeys)
        }
        try Self.withBundle(holding: Self.glanceKeys + Self.sentenceKeys.dropLast()) { bundle in
            #expect(Self.missingKeys(in: bundle) == [Self.sentenceKeys.last])
        }
        try Self.withBundle(holding: Self.glanceKeys + Self.sentenceKeys) { bundle in
            #expect(Self.missingKeys(in: bundle) == [])
        }
    }

    @Test(arguments: Key.all)
    func `a key is its English text, with each argument where its placeholder is`(_ key: Key) {
        let arguments = ["\u{1}A", "\u{1}B", "\u{1}C", "\u{1}D"]
        var expected = key.resource(arguments).key
        for argument in arguments {
            guard let placeholder = expected.range(of: "%@") else { break }
            expected.replaceSubrange(placeholder, with: argument)
        }
        #expect(key.text(arguments) == expected)
        #expect(!expected.contains("%@"), "a key has more placeholders than arguments")
    }

    /// The names of the types that declare themselves a `WordsKey` in the package's sources, read from the files.
    static func declaredKinds() throws -> Set<String> {
        let sources = Repository.root.appending(path: "Packages/SightExplain/Sources/SightExplain")
        let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        let declaration = /(?:enum|struct|extension)\s+(\w+)\s*:[^{]*\bWordsKey\b/
        var kinds: Set<String> = []
        for case let file as URL in files where file.pathExtension == "swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            for match in text.matches(of: declaration) {
                kinds.insert(String(match.output.1))
            }
        }
        return kinds
    }

    /// `Key.all` is a list kept by hand, so a kind of key left off it would escape every check above.
    @Test func `every kind of key the sources declare is in the list of all keys`() throws {
        let listed = Set(Key.all.map { String(describing: type(of: $0.key)) })
        let declared = try Self.declaredKinds()
        #expect(declared.count >= 16, "the sources were not read")
        #expect(declared.subtracting(listed).isEmpty, "not listed: \(declared.subtracting(listed).sorted())")
        #expect(listed.subtracting(declared).isEmpty)
    }

    /// A sentence marks where each name stands with private-use characters while it is put together (`NameMarker`), so
    /// no key's words may hold one, or they would read as a name's place. A translation must not either (M1-22).
    @Test(arguments: Key.all)
    func `no key's words hold a private-use character, which marks where a name stands`(_ key: Key) {
        let words = key.text(["A", "B", "C", "D"])
        #expect(!words.unicodeScalars.contains { $0.properties.generalCategory == .privateUse })
        #expect(!words.unicodeScalars.contains(where: NameMarker.isMarker))
    }

    @Test func `no two keys share their English text`() {
        let keys = Key.all.map { $0.resource(["A", "B", "C", "D"]).key }
        #expect(Set(keys).count == keys.count)
    }
}
