// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

/// What the sheet with the apps treated as browsers draws of its model (docs/engineering/views.md §20.7), as whole
/// values. The samples of the previews and the reference images are held to it. The list is made up.
@Suite(.hangCeiling)
@MainActor
struct BrowserListPageTests {
    private typealias Samples = BrowserListSamples

    /// No name is reserved but those the page reserves itself, of the browsers Sight comes with.
    nonisolated static let context = SentenceContext(
        reserved: .withoutRegistry,
        suffixes: ActivityDemoTests.suffixes,
        formatter: UpdateFixtures.formatter
    )

    /// Sight's own list, from the bundled file. With no file it is empty, and no page here is as its sample.
    nonisolated static let known: [ListedBrowser] = {
        let catalog = try? BrowserCatalog(decoding: ActivityDemoTests.bytes("Resources/Registry/browsers.json"))
        return (catalog?.entries ?? []).enumerated().map { place, entry in
            ListedBrowser(id: .init(Int64(place + 1)), name: .init(entry), reason: .ownList)
        }
    }()

    nonisolated static let all = known + [
        ListedBrowser(id: .init(9), name: app("Meadow"), reason: .isDefault, clearing: .underWay),
        // No other row has its name, so where it was is not said.
        ListedBrowser(
            id: .init(10), name: app("Harbor"), reason: .wasDefault,
            place: ObservedString("/Applications/Harbor.app"), isMissing: true
        ),
        ListedBrowser(
            id: .init(11), name: app("Orbit"), reason: .added, place: ObservedString("/Applications/Orbit.app")
        ),
        ListedBrowser(
            id: .init(12), name: app("Orbit"), reason: .added, clearing: .noRoom(needed: 1_200_000_000),
            place: ObservedString(BrowserListSamples.longPlace)
        ),
    ]

    nonisolated static func app(_ name: String) -> ListedBrowser.Name {
        .app(ObservedString(name))
    }

    private func page(_ model: BrowserListModel) -> BrowserListPage {
        model.page(Self.context)
    }

    @Test func `the list with each reason an app is there for`() {
        let page = page(BrowserListModel(service: ScriptedBrowserList(Self.all)))
        // A cell never prints its words, so what is heard of each is compared first, for a failure that says which.
        #expect(page.rows.map(\.name.spoken) == Samples.list.rows.map(\.name.spoken))
        #expect(page.rows.map(\.place?.spoken) == Samples.list.rows.map(\.place?.spoken))
        #expect(page == Samples.list)
    }

    @Test func `demo mode's list says that it doesn't change`() {
        #expect(page(BrowserListModel(demo: Self.known)) == Samples.inDemoMode)
    }

    @Test func `the list with why an app was not added`() async throws {
        let entry = try #require(ActivityDemoTests.registry?.entries.first { $0.name.untrusted == "Claude Code" })
        let service = ScriptedBrowserList(Self.all)
        service.choice = .refused(.knownAgent(entry))
        let model = BrowserListModel(service: service)
        model.add()
        await model.task?.value
        #expect(page(model) == Samples.refused)
    }

    /// A browser Sight comes with is known by its signature, and this app has only its name.
    @Test func `an app that calls itself Safari is not called so in its row, a refusal or a question`() async {
        let service = ScriptedBrowserList(Self.known + [
            ListedBrowser(id: .init(9), name: Self.app("Safari"), reason: .added),
        ])
        service.choice = .refused(.alreadyListed(ObservedString("Safari")))
        let model = BrowserListModel(service: service)
        model.add()
        await model.task?.value
        #expect(page(model).rows.first?.name.spoken == "“Safari”")
        #expect(page(model).rows.last?.name.spoken == "A program named Safari")
        guard case let .refusal(words) = page(model).line else {
            Issue.record("the page says no refusal")
            return
        }
        #expect(words.spoken == "A program named Safari is already on the list.")
        model.remove(.init(9))
        #expect(page(model).question?.title.spoken == "Stop treating a program named Safari as a browser?")
    }

    @Test func `the two questions, each of its own kind`() async {
        let service = ScriptedBrowserList(Self.all)
        service.choice = .app(BrowserListModelTests.orbit)
        let model = BrowserListModel(service: service)
        model.add()
        await model.task?.value
        #expect(page(model) == Samples.adding)
        model.cancel()
        model.remove(.init(11))
        #expect(page(model) == Samples.removing)
        model.cancel()
        #expect(page(model) == Samples.list)
    }

    /// While an app is being chosen, and while the list is being changed.
    @Test func `nothing can be pressed twice`() async {
        let service = ScriptedBrowserList(Self.all)
        let model = BrowserListModel(service: service)
        service.gate.hold()
        model.add()
        await service.gate.began()
        #expect(page(model) == Samples.page(Samples.all, canChange: false))
        service.gate.letGo()
        await model.task?.value
        service.gate.hold()
        model.remove(.init(11))
        model.confirm()
        await service.gate.began()
        #expect(page(model) == Samples.page(Samples.all, canChange: false))
        service.gate.letGo()
        await model.task?.value
        #expect(page(model) == Samples.page(Samples.all.filter { $0.id != 11 }.map(Self.withoutPlace)))
    }

    @Test func `a list that is not known has no row, and nothing can be added to it`() {
        #expect(page(BrowserListModel(service: ScriptedBrowserList(nil))) == Samples.page([], canChange: false))
    }

    /// An empty sheet would say that nothing is treated as a browser.
    @Test func `a list that could not be read says so, until it is there`() {
        let service = ScriptedBrowserList(nil)
        service.isUnreadable = true
        let model = BrowserListModel(service: service)
        #expect(page(model).line == .always(BrowserListText.unreadable))
        #expect(!model.canChange && page(model).rows.isEmpty)
        service.browsers = Self.all
        #expect(page(model).line == nil)
        #expect(!BrowserListModel(demo: []).isUnreadable)
    }

    /// The place is said only where another row shows the same name.
    private static func withoutPlace(_ row: BrowserListPage.Row) -> BrowserListPage.Row {
        BrowserListPage.Row(
            id: row.id, name: row.name, reason: row.reason, note: row.note, place: nil, canRemove: row.canRemove
        )
    }
}
