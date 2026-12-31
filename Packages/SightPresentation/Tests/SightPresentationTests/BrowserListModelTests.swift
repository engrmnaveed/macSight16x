// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain
@testable import SightPresentation
import Testing

/// The list of apps treated as browsers (M6-16; docs/engineering/views.md §20.4): each change is asked first and made
/// once, and nothing changes that the person did not answer. The apps are made up.
@Suite(.hangCeiling)
@MainActor
struct BrowserListModelTests {
    static let orbit = BrowserCandidate(number: 1, name: ObservedString("Orbit"))

    nonisolated static func browser(_ number: Int64, _ reason: ListedBrowser.Reason) -> ListedBrowser {
        ListedBrowser(id: .init(number), name: .app(ObservedString("App \(number)")), reason: reason)
    }

    static let listed = [
        browser(1, .ownList), browser(2, .isDefault), browser(3, .wasDefault), browser(4, .added),
        ListedBrowser(id: .init(5), name: .webPages, reason: .ownList),
    ]

    static func title(_ model: BrowserListModel) -> String? {
        model.question(ActivityFeedTests.context)?.title.text
    }

    // MARK: Adding

    @Test func `an app is added only after the question, and once`() async {
        let service = ScriptedBrowserList(Self.listed)
        service.choice = .app(Self.orbit)
        let model = BrowserListModel(service: service)
        model.add()
        await model.task?.value
        #expect(service.calls == [.choose])
        #expect(model.stage == .adding(Self.orbit))
        let deletion = DeleteEverythingModel(eraser: nil, browsers: model)
        #expect(deletion.pendingChange == nil)
        #expect(Self.title(model) == "Treat Orbit as a browser?")
        #expect(!model.canChange)

        service.gate.hold()
        model.confirm()
        model.confirm()
        await service.gate.began()
        #expect(deletion.pendingChange == model.task)
        #expect(model.stage == .changing)
        #expect(Self.title(model) == nil)
        model.add()
        model.remove(.init(4))
        #expect(model.stage == .changing)
        service.gate.letGo()
        await model.task?.value
        #expect(service.calls == [.choose, .add(Self.orbit)])
        #expect(model.stage == .list)
        #expect(model.refusal == nil)
        #expect(model.browsers?.last?.clearing == .underWay)
    }

    @Test func `choosing no app, or answering no, changes nothing`() async {
        let service = ScriptedBrowserList(Self.listed)
        let model = BrowserListModel(service: service)
        model.add()
        await model.task?.value
        #expect(model.stage == .list)

        service.choice = .app(Self.orbit)
        model.add()
        await model.task?.value
        model.cancel()
        model.confirm()
        await model.task?.value
        #expect(service.calls == [.choose, .choose])
        #expect(model.browsers == Self.listed)
    }

    @Test func `an app that can't be added is refused with no question`() async {
        let service = ScriptedBrowserList(Self.listed)
        service.choice = .refused(.partOfMacOS(Self.orbit.name))
        let model = BrowserListModel(service: service)
        model.add()
        await model.task?.value
        #expect(model.stage == .list)
        #expect(model.refusal == .partOfMacOS(Self.orbit.name))

        // The next try begins with a clean page.
        service.choice = nil
        model.add()
        #expect(model.refusal == nil)
        await model.task?.value
    }

    @Test func `a list that could not be saved says so, and is as it was`() async {
        let service = ScriptedBrowserList(Self.listed)
        service.choice = .app(Self.orbit)
        service.refusal = .notSaved
        let model = BrowserListModel(service: service)
        model.add()
        await model.task?.value
        model.confirm()
        await model.task?.value
        #expect(model.refusal == .notSaved)
        #expect(model.browsers == Self.listed)
        #expect(model.canChange)
    }

    // MARK: Taking off

    @Test func `an app is taken off only after the question`() async {
        let service = ScriptedBrowserList(Self.listed)
        let model = BrowserListModel(service: service)
        model.remove(.init(4))
        #expect(Self.title(model) == "Stop treating “App 4” as a browser?")
        #expect(service.calls.isEmpty)
        model.confirm()
        await model.task?.value
        #expect(service.calls == [.remove(.init(4))])
        #expect(model.browsers?.contains { $0.id == .init(4) } == false)
    }

    /// Sight's own list, the default browser and one that is not on the list.
    @Test(arguments: [1, 2, 5, 77] as [Int64])
    func `what can't be taken off is never asked about`(number: Int64) {
        let model = BrowserListModel(service: ScriptedBrowserList(Self.listed))
        model.remove(.init(number))
        #expect(model.stage == .list)
    }

    /// The person made it their default while the question stood, and the list in front of the model says so.
    @Test func `one that became the default meanwhile stays, and the page says why`() async {
        let service = ScriptedBrowserList(Self.listed)
        let model = BrowserListModel(service: service)
        model.remove(.init(3))
        service.browsers = [Self.browser(3, .isDefault)]
        model.confirm()
        await model.task?.value
        #expect(model.refusal == .isDefault(ObservedString("App 3")))
        #expect(model.stage == .list)
        #expect(service.calls.isEmpty)
    }

    /// The list did not show it yet. The service looks last, and its answer is shown the same way.
    @Test func `so does one that the service finds to be the default`() async {
        let service = ScriptedBrowserList(Self.listed)
        let model = BrowserListModel(service: service)
        let name = ObservedString("App 3")
        model.remove(.init(3))
        service.refusal = .isDefault(name)
        model.confirm()
        await model.task?.value
        #expect(service.calls == [.remove(.init(3))])
        #expect(model.refusal == .isDefault(name))
        #expect(model.browsers == Self.listed)
    }

    /// It left the list while the question stood, or a newer registry made it one of Sight's own, or the list is not
    /// known any more. The list shows how it is, so there is nothing to say.
    @Test(arguments: [[], [browser(4, .ownList)], nil])
    func `one that can't be taken off any more is not asked of the service`(meanwhile: [ListedBrowser]?) async {
        let service = ScriptedBrowserList(Self.listed)
        let model = BrowserListModel(service: service)
        model.remove(.init(4))
        #expect(Self.title(model) != nil)
        service.browsers = meanwhile
        model.confirm()
        await model.task?.value
        #expect(service.calls.isEmpty)
        #expect(model.stage == .list)
        #expect(model.refusal == nil)
    }

    @Test func `to ask about an app forgets why the last change did not happen`() async {
        let service = ScriptedBrowserList(Self.listed)
        service.refusal = .notSaved
        let model = BrowserListModel(service: service)
        model.remove(.init(4))
        model.confirm()
        await model.task?.value
        #expect(model.refusal == .notSaved)
        model.remove(.init(3))
        #expect(model.stage == .removing(Self.listed[2]))
        #expect(model.refusal == nil)
    }

    // MARK: The sheet closes

    @Test func `an app chosen after the sheet closed is dropped`() async {
        let service = ScriptedBrowserList(Self.listed)
        service.choice = .app(Self.orbit)
        service.gate.hold()
        let model = BrowserListModel(service: service)
        model.add()
        let choosing = model.task
        await service.gate.began()
        model.closed()
        #expect(model.stage == .list)
        service.gate.letGo()
        await choosing?.value
        #expect(model.stage == .list)
        #expect(service.calls == [.choose, .stopChoosing])
    }

    /// The panel is macOS's and stands beside the sheet, so it would stay when the sheet goes, and the next press would
    /// open a second one.
    @Test func `the panel closes with the sheet, and the next press has the only one`() async {
        let service = ScriptedBrowserList(Self.listed)
        let model = BrowserListModel(service: service)
        service.gate.hold()
        model.add()
        let first = model.task
        await service.gate.began()
        #expect(service.panels == 1)
        model.closed()
        #expect(service.panels == 0)

        service.choice = .app(Self.orbit)
        service.gate.hold()
        model.add()
        await first?.value
        await service.gate.began()
        #expect(model.stage == .choosing)
        #expect(service.panels == 1)
        service.gate.letGo()
        await model.task?.value
        #expect(model.stage == .adding(Self.orbit))
        #expect(service.mostPanels == 1)
        #expect(service.calls == [.choose, .stopChoosing, .choose])
    }

    @Test func `with no panel open there is none to close`() async {
        let service = ScriptedBrowserList(Self.listed)
        service.choice = .app(Self.orbit)
        let model = BrowserListModel(service: service)
        model.closed()
        model.add()
        await model.task?.value
        model.closed()
        #expect(service.calls == [.choose])
    }

    @Test func `the sheet closes at a question: nothing changes`() async {
        let service = ScriptedBrowserList(Self.listed)
        let model = BrowserListModel(service: service)
        model.remove(.init(4))
        model.closed()
        model.confirm()
        await model.task?.value
        #expect(service.calls.isEmpty)
    }

    @Test func `the sheet closes during a change: it goes on, and a refusal is told later`() async {
        let service = ScriptedBrowserList(Self.listed)
        service.refusal = .notSaved
        service.gate.hold()
        let model = BrowserListModel(service: service)
        model.remove(.init(4))
        model.confirm()
        await service.gate.began()
        model.closed()
        #expect(model.stage == .changing)
        service.gate.letGo()
        await model.task?.value
        #expect(model.refusal == .notSaved)
        model.closed()
        #expect(model.refusal == nil)
    }

    // MARK: No list, and demo mode

    @Test func `a list that is not known can't be changed`() async {
        let service = ScriptedBrowserList(nil)
        let model = BrowserListModel(service: service)
        #expect(model.browsers == nil)
        #expect(!model.canChange)
        model.add()
        model.remove(.init(4))
        #expect(service.calls.isEmpty)
        await model.refresh()
        #expect(service.looks == 1)
    }

    @Test func `demo mode shows its list and changes nothing`() async {
        let model = BrowserListModel(demo: Self.listed)
        #expect(model.isDemo)
        #expect(model.browsers == Self.listed)
        #expect(!model.canChange)
        model.add()
        model.remove(.init(4))
        model.confirm()
        await model.refresh()
        #expect(model.stage == .list)
        #expect(model.task == nil)
    }
}
