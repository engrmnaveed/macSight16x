// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightExplain
import Testing

/// Every string a sentence is built from is looked up where `GlanceStatusText`'s are, keyed by its English text, so
/// that the String Catalog M1-22 makes for this package cannot leave a sentence's key out without a test failing.
struct WordsKeyTests {
    /// Every key of both kinds.
    enum Key: Sendable, CustomTestStringConvertible {
        case sentence(SentenceKey)
        case phrase(PhraseKey)

        static let all = SentenceKey.allCases.map(Key.sentence) + PhraseKey.allCases.map(Key.phrase)

        func resource(_ first: String, _ second: String) -> LocalizedStringResource {
            switch self {
            case let .sentence(key): key.resource(first, second)
            case let .phrase(key): key.resource(first, second)
            }
        }

        func text(_ first: String, _ second: String) -> String {
            switch self {
            case let .sentence(key): key.text(first, second)
            case let .phrase(key): key.text(first, second)
            }
        }

        var testDescription: String {
            resource("A", "B").key
        }
    }

    /// `GlanceStatusText`'s keys, as `String(localized:)` makes them from its literals.
    static let glanceKeys = ["Vitals are live.", "This Mac is offline.", "%@, vitals only", "%@, demo mode"]

    /// Text that no table holds, given as the value to return when a key is not found.
    static let missing = "\u{1}not found\u{1}"

    static func isFound(_ key: String) -> Bool {
        SentenceKey.lookupBundle.localizedString(forKey: key, value: missing, table: nil) != missing
    }

    static func url(of bundle: LocalizedStringResource.BundleDescription) -> URL? {
        switch bundle {
        case .main: Bundle.main.bundleURL
        case let .atURL(url): url
        case let .forClass(type): Bundle(for: type).bundleURL
        @unknown default: nil
        }
    }

    @Test func `both kinds share one place to look words up, the main bundle while the package has no resources`() {
        #expect(SentenceKey.lookupBundle.bundleURL == PhraseKey.lookupBundle.bundleURL)
        #expect(SentenceKey.lookupBundle.bundleURL == Bundle.main.bundleURL)
    }

    @Test(arguments: Key.all)
    func `a key is declared for the bundle and table it is looked up in`(_ key: Key) {
        let resource = key.resource("A", "B")
        #expect(resource.table == nil)
        #expect(Self.url(of: resource.bundle) == SentenceKey.lookupBundle.bundleURL)
    }

    @Test(arguments: Key.all)
    func `a key is found exactly where GlanceStatusText's are`(_ key: Key) {
        let glanceFound = Self.glanceKeys.map(Self.isFound)
        // Today no table holds any of them; once a catalog holds GlanceStatusText's keys, it must hold this one too.
        #expect(Set(glanceFound).count == 1, "GlanceStatusText's own keys are found in some places and not others")
        #expect(Self.isFound(key.resource("A", "B").key) == glanceFound.first)
    }

    @Test(arguments: Key.all)
    func `a key is its English text, with each argument where its placeholder is`(_ key: Key) {
        let arguments = ["\u{1}A", "\u{1}B"]
        var expected = key.resource(arguments[0], arguments[1]).key
        for argument in arguments {
            guard let placeholder = expected.range(of: "%@") else { break }
            expected.replaceSubrange(placeholder, with: argument)
        }
        #expect(key.text(arguments[0], arguments[1]) == expected)
        #expect(!expected.contains("%@"), "a key has more placeholders than arguments")
    }

    @Test func `no two keys share their English text`() {
        let keys = Key.all.map { $0.resource("A", "B").key }
        #expect(Set(keys).count == keys.count)
    }
}
