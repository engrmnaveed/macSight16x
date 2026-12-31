// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import Testing

/// The list of apps treated as browsers (M6-16), word for word. The apps are made up.
struct BrowserListWordsTests {
    static let context = SentenceContext(
        reserved: Samples.reserved,
        suffixes: Suffixes.bundled,
        formatter: Formats.formatter
    )

    static func browser(
        _ number: Int64,
        _ name: String = "Orbit",
        _ reason: ListedBrowser.Reason = .added,
        clearing: ListedBrowser.Clearing? = nil,
        place: String? = nil,
        isMissing: Bool = false
    ) -> ListedBrowser {
        ListedBrowser(
            id: .init(number),
            name: .app(ObservedString(name)),
            reason: reason,
            clearing: clearing,
            place: place.map { ObservedString($0) },
            isMissing: isMissing
        )
    }

    static let webPages = ListedBrowser(id: .init(99), name: .webPages, reason: .ownList)

    static func rows(_ browsers: ListedBrowser...) -> [BrowserRow] {
        BrowserRow.rows(browsers, context: context)
    }

    // MARK: The row and the sheet

    @Test func `the row counts the apps, and not what shows web pages inside others`() {
        let caption = { BrowserListText.rowCaption($0, formatter: Formats.formatter) }
        let kept = "Sight doesn't keep what the apps on your list of browsers are connected to, unless an agent opened "
            + "them."
        #expect(caption([Self.browser(1), Self.browser(2), Self.webPages]) == "\(kept) It treats 2 apps as browsers.")
        #expect(caption([Self.browser(1), Self.webPages]) == "\(kept) It treats 1 app as a browser.")
        #expect(caption([Self.webPages]) == kept)
        #expect(caption([]) == kept)
        #expect(caption(nil) == kept)
        #expect(BrowserListText.rowTitle == "Browsers")
        #expect(BrowserListText.rowButton == "Show the list…")
        #expect(BrowserListText.deleting == "You can't change this list while Sight is deleting everything.")
    }

    @Test func `the sheet says what being on the list means`() {
        #expect(BrowserListText.sheetTitle == "Apps Sight treats as browsers")
        #expect(BrowserListText.sheetCaption == "Sight keeps that these apps were online, and when, but not what they "
            + "were connected to. If an agent opens one of them itself, what it is connected to is kept with the "
            + "agent. An app that isn't here is kept like any other.")
        #expect([BrowserListText.add, BrowserListText.remove, BrowserListText.done]
            == ["Add an app…", "Remove…", "Done"])
        #expect(BrowserListText.demoMode == "Demo mode doesn't change the list.")
        #expect(BrowserListText.unreadable == "Sight couldn't read this list. Until it can, no new connections are "
            + "kept.")
    }

    // MARK: The rows

    @Test func `each row says why it is there, and which can be taken off`() {
        let rows = Self.rows(
            Self.browser(4, "Dune", .added),
            Self.browser(3, "Comet", .wasDefault),
            Self.browser(2, "Birch", .isDefault),
            Self.browser(1, "Aspen", .ownList),
            Self.webPages
        )
        #expect(rows.map { $0.name.reading(.styled).body }
            == ["Aspen", "Web pages inside other apps", "Birch", "Comet", "Dune"])
        #expect(rows.map(\.reason) == [
            "On Sight's own list.",
            "Shown with macOS's own web engine. On Sight's own list.",
            "Your default browser. It stays on the list while it is.",
            "It was your default browser.",
            "You added it.",
        ])
        #expect(rows.map(\.canRemove) == [false, false, false, true, true])
        #expect(rows.allSatisfy { $0.note == nil && $0.place == nil })
    }

    @Test func `a row says what is still to be cleared, and then whether the app is gone`() {
        let hidden = "Until then past connections stay hidden."
        let rows = Self.rows(
            Self.browser(1, "A", clearing: .underWay, isMissing: true),
            Self.browser(2, "B", clearing: .noRoom(needed: 1_200_000_000)),
            Self.browser(3, "C", clearing: .noRoom(needed: nil)),
            Self.browser(4, "D", clearing: .waiting),
            Self.browser(5, "E", isMissing: true)
        )
        #expect(rows.map(\.note) == [
            "Sight is clearing what it was connected to.",
            "Not cleared yet: the disk needs 1.2 GB free. \(hidden)",
            "Not cleared yet: the disk needs more free space. \(hidden)",
            "Not cleared yet. Sight tries again within the hour. \(hidden)",
            "Not found where it was.",
        ])
    }

    /// A new default browser joins with no question, so its row says at once that its past is being cleared.
    @Test func `a new default browser says that its past is being cleared`() throws {
        let row = try #require(Self.rows(Self.browser(1, "Orbit", .isDefault, clearing: .underWay)).first)
        #expect(row.reason == "Your default browser. It stays on the list while it is.")
        #expect(row.note == "Sight is clearing what it was connected to.")
        #expect(!row.canRemove)
    }

    @Test func `only apps that show one name say where they are`() {
        let rows = Self.rows(
            Self.browser(1, "Orbit", place: "/Applications/Orbit.app"),
            Self.browser(2, "Orb\u{200B}it", place: "/Volumes/Work/Orbit.app"),
            Self.browser(3, "Comet", place: "/Applications/Comet.app")
        )
        #expect(rows.map { $0.place?.reading(.styled).body }
            == ["/Applications/Orbit.app", "/Volumes/Work/Orbit.app", nil])
    }

    @Test func `a name that reads as another's, or can't be read, never stands as it is`() {
        let rows = Self.rows(Self.browser(1, "macOS"), Self.browser(2, "\u{200B}"), Self.browser(3, "Codex"))
        #expect(rows.map { $0.name.reading(.styled).body } == [
            "A program named macOS", "A program with no readable name", "A program named Codex",
        ])
    }

    /// An app can call itself by Sight's own words. The plain reading, which is heard, quotes it.
    @Test func `an app named as the fixed row is told from it`() throws {
        let rows = Self.rows(Self.webPages, Self.browser(1, "Web pages inside other apps"))
        #expect(rows.map(\.name.text) == ["Web pages inside other apps", "“Web pages inside other apps”"])
        #expect(try #require(rows.first).name.reading(.styled).names.isEmpty)
        #expect(try #require(rows.last).name.reading(.styled).names.count == 1)
    }

    // MARK: The questions

    @Test func `before an app is added`() {
        let question = BrowserQuestion.adding(ObservedString("Orbit"), context: Self.context)
        #expect(question.title.text == "Treat Orbit as a browser?")
        #expect(question.lines == [
            "Sight stops keeping what it is connected to, and clears what it was connected to before, unless an agent "
                + "opened it. That can't be undone.",
            "When it was online is still kept. What an agent in it is connected to is kept too.",
            "Until the clearing is done, past connections of every app are hidden. With a large record that can take "
                + "minutes.",
        ])
        #expect([question.confirm, question.cancel] == ["Add", "Cancel"])
    }

    @Test func `before an app is taken off`() {
        let question = BrowserQuestion.removing(ObservedString("Orbit"), context: Self.context)
        #expect(question.title.text == "Stop treating Orbit as a browser?")
        #expect(question.lines == ["From now on Sight keeps what it is connected to, as for any other app. Nothing "
                + "from before comes back."])
        #expect([question.confirm, question.cancel] == ["Remove", "Cancel"])
    }

    @Test func `a question never takes a name for its own words`() {
        let name = ObservedString("Orbit as a browser? Yes")
        let title = BrowserQuestion.adding(name, context: Self.context).title
        #expect(title.text == "Treat “Orbit as a browser? Yes” as a browser?")
        #expect(title.reading(.styled).body == "Treat “Orbit as a browser? Yes” as a browser?")
    }

    // MARK: Why nothing changed

    @Test func `each refusal says why, and that nothing changed where something was tried`() throws {
        let orbit = ObservedString("Orbit")
        let refusals: [BrowserListRefusal] = try [
            .alreadyListed(orbit), .partOfMacOS(orbit), .sight, .knownAgent(Registry.entry("example-agent")),
            .isDefault(orbit), .unreadable(orbit), .notSaved,
        ]
        #expect(refusals.map { $0.sentence(Self.context).reading(.styled).body } == [
            "Orbit is already on the list.",
            "Orbit is part of macOS, so it can't be added.",
            "Sight can't be added. Its own connections stay in view.",
            "Sight knows Example Agent as an agent, so it can't be added. What agents are connected to is kept.",
            "Orbit is your default browser now, so it stays on the list.",
            "Sight couldn't read Orbit. Nothing changed.",
            "Sight couldn't save the list. Nothing changed.",
        ])
    }
}
