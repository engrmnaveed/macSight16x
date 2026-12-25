// SPDX-License-Identifier: Apache-2.0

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

    /// No name is reserved, so an app here is called what it calls itself, whatever browsers the registry has.
    nonisolated static let context = SentenceContext(
        reserved: .withoutRegistry,
        suffixes: ActivityDemoTests.suffixes,
        formatter: UpdateFixtures.formatter
    )

    /// Names alone: no app is known by anything here.
    nonisolated static let known = [
        "Safari", "Google Chrome", "Firefox", "Microsoft Edge", "Brave", "Arc", "Opera",
    ].enumerated().map { place, name in
        ListedBrowser(id: .init(Int64(place + 1)), name: .app(ObservedString(name)), reason: .ownList)
    } + [ListedBrowser(id: .init(8), name: .webPages, reason: .ownList)]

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

    /// The place is said only where another row shows the same name.
    private static func withoutPlace(_ row: BrowserListPage.Row) -> BrowserListPage.Row {
        BrowserListPage.Row(
            id: row.id, name: row.name, reason: row.reason, note: row.note, place: nil, canRemove: row.canRemove
        )
    }
}
