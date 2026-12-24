// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
@testable import SightExplain
import Testing

/// What an app on the list of browsers is called, with a registry that lists a browser: the registry's own by the
/// registry's name, and an app that only calls itself so as any other with a reserved name. The registry is made up,
/// as the sentence tests' is.
struct BrowserNameTests {
    static let json = """
    {"schema":1,"kind":"agents","sequence":1,"updated":"2026-12-10","agents":[\
    {"key":"example-browser","name":"Example Browser","vendor":"Example Vendor","kind":"app","surface":"browser",\
    "sessionRoot":false,"match":[{"kind":"codeSignature","teamId":"EXAMPLETM1","signingId":"com.example.browser"}],\
    "modelHosts":[],"defaultScope":"model-only"}]}
    """

    /// The name of the registry's browser, as an app gives it to itself.
    static let claimed = ObservedString("Example Browser")

    let entry: RegistryEntry
    let context: SentenceContext

    init() throws {
        let registry = try AgentRegistry(decoding: Array(Self.json.utf8))
        entry = try #require(registry.entries.first)
        context = SentenceContext(
            reserved: ReservedNames(registry: registry),
            suffixes: Suffixes.bundled,
            formatter: Formats.formatter
        )
    }

    /// One that the registry knows, and one that says it is the same.
    private var both: [ListedBrowser] {
        [
            ListedBrowser(
                id: .init(1),
                name: .known(entry),
                reason: .ownList,
                place: ObservedString("/Applications/Example Browser.app")
            ),
            ListedBrowser(
                id: .init(2),
                name: .app(Self.claimed),
                reason: .added,
                place: ObservedString("/Volumes/Work/Example Browser.app")
            ),
        ]
    }

    @Test func `a browser of the registry is called by its name, and an app that says it is one is not`() {
        let rows = BrowserRow.rows(both, context: context)
        #expect(rows.map { $0.name.reading(.styled).body } == ["Example Browser", "A program named Example Browser"])
        #expect(rows.map(\.name.text) == ["“Example Browser”", "A program named “Example Browser”"])
        #expect(rows.map(\.reason) == ["On Sight's own list.", "You added it."])
        #expect(rows.map(\.canRemove) == [false, true])
        // The two names differ as they are shown, so neither row says where its app is.
        #expect(rows.allSatisfy { $0.place == nil })
    }

    /// Nobody takes off what Sight comes with, whatever else is said of it.
    @Test(arguments: ListedBrowser.Reason.allCases)
    func `a browser of the registry has no button that takes it off`(reason: ListedBrowser.Reason) {
        #expect(!ListedBrowser(id: .init(1), name: .known(entry), reason: reason).canRemove)
        #expect(!ListedBrowser(id: .init(1), name: .webPages, reason: reason).canRemove)
    }

    @Test func `it is counted among the apps`() {
        let caption = BrowserListText.rowCaption(both, formatter: Formats.formatter)
        #expect(caption.hasSuffix("It treats 2 apps as browsers."))
    }

    @Test func `so is it when it is chosen again`() {
        let refusals: [BrowserListRefusal] = [.alreadyKnown(entry), .alreadyListed(Self.claimed)]
        #expect(refusals.map { $0.sentence(context).reading(.styled).body } == [
            "Example Browser is already on the list.",
            "A program named Example Browser is already on the list.",
        ])
    }

    @Test func `the question about an app that says it is one does not call it so`() {
        let question = BrowserQuestion.adding(Self.claimed, context: context)
        #expect(question.title.reading(.styled).body == "Treat a program named Example Browser as a browser?")
    }
}
