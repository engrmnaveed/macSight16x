// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
@testable import SightExplain
import Testing

/// What an app on the list of browsers is called: a browser of Sight's own list by the list's name, and an app that
/// only calls itself so as any other with a reserved name. The list is made up, as the sentence tests' registry is.
struct BrowserNameTests {
    static let json = """
    {"schema":1,"kind":"browsers","sequence":1,"updated":"2026-12-29","browsers":[\
    {"name":"Example Browser","kind":"browser","programs":[\
    {"kind":"codeSignature","teamId":"EXAMPLETM1","signingId":"com.example.browser","files":["Example Browser"]}]},\
    {"name":"Example Pages","kind":"webViews","programs":[\
    {"kind":"partOfMacOS","signingId":"com.example.pages","files":["example-pages"]}]}]}
    """

    /// The name of the list's browser, as an app gives it to itself.
    static let claimed = ObservedString("Example Browser")

    static let context = BrowserListWordsTests.context

    let entry: BrowserEntry
    let pages: BrowserEntry

    init() throws {
        let entries = try BrowserCatalog(decoding: Array(Self.json.utf8)).entries
        entry = try #require(entries.first)
        pages = try #require(entries.last)
    }

    /// One that Sight knows, and one that says it is the same.
    private var both: [ListedBrowser] {
        [
            ListedBrowser(
                id: .init(1),
                name: .init(entry),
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

    @Test func `an entry of the list gives a browser its name, and web pages inside other apps their own row`() {
        #expect(ListedBrowser.Name(entry) == .known(entry))
        #expect(ListedBrowser.Name(pages) == .webPages)
        let listed = ListedBrowser(id: .init(1), name: .init(pages), reason: .ownList)
        let rows = BrowserRow.rows([listed], context: Self.context)
        #expect(rows.map(\.name.text) == ["Web pages inside other apps"])
        #expect(rows.map(\.reason) == ["Shown with macOS's own web engine. On Sight's own list."])
    }

    @Test func `a browser Sight knows is called by its name, and an app that says it is one is not`() {
        let rows = BrowserRow.rows(both, context: Self.context)
        #expect(rows.map { $0.name.reading(.styled).body } == ["Example Browser", "A program named Example Browser"])
        #expect(rows.map(\.name.text) == ["“Example Browser”", "A program named “Example Browser”"])
        #expect(rows.map(\.reason) == ["On Sight's own list.", "You added it."])
        #expect(rows.map(\.canRemove) == [false, true])
        // The two names differ as they are shown, so neither row says where its app is.
        #expect(rows.allSatisfy { $0.place == nil })
    }

    /// Elsewhere the browser itself is known by the name of its app alone, and would be the one marked.
    @Test func `the names are reserved on the list alone`() {
        let shown = { (context: SentenceContext) in
            SentenceName(observed: Self.claimed, reserved: context.reserved).readsAsAnother
        }
        #expect(!shown(Self.context))
        #expect(shown(Self.context.reserving(both)))
        #expect(!shown(Self.context.reserving(Array(both.dropFirst()))))
        // What was reserved before still is.
        let context = Self.context.reserving(both)
        #expect(SentenceName(observed: ObservedString("Codex"), reserved: context.reserved).readsAsAnother)
    }

    /// Nobody takes off what Sight comes with, whatever else is said of it.
    @Test(arguments: ListedBrowser.Reason.allCases)
    func `a browser Sight knows has no button that takes it off`(reason: ListedBrowser.Reason) {
        #expect(!ListedBrowser(id: .init(1), name: .known(entry), reason: reason).canRemove)
        #expect(!ListedBrowser(id: .init(1), name: .webPages, reason: reason).canRemove)
    }

    @Test func `it is counted among the apps`() {
        let caption = BrowserListText.rowCaption(both, formatter: Formats.formatter)
        #expect(caption.hasSuffix("It treats 2 apps as browsers."))
    }

    @Test func `so is it when it is chosen again`() {
        let refusals: [BrowserListRefusal] = [.alreadyKnown(entry), .alreadyListed(Self.claimed)]
        let context = Self.context.reserving(both)
        #expect(refusals.map { $0.sentence(context).reading(.styled).body } == [
            "Example Browser is already on the list.",
            "A program named Example Browser is already on the list.",
        ])
    }

    @Test func `the question about an app that says it is one does not call it so`() {
        let question = BrowserQuestion.adding(Self.claimed, context: Self.context.reserving(both))
        #expect(question.title.reading(.styled).body == "Treat a program named Example Browser as a browser?")
    }
}
