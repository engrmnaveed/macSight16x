// SPDX-License-Identifier: Apache-2.0

import Observation
import SightCore
import SightExplain

/// The list of apps Sight treats as browsers, as Settings shows and changes it (M6-16; docs/engineering/views.md
/// §20.4).
///
/// One change at a time, each asked first, and one answer changes the list once. A change that began goes on when the
/// sheet closes.
@MainActor
@Observable
public final class BrowserListModel {
    /// Where the sheet is.
    public enum Stage: Sendable, Hashable {
        /// The list is shown, and nothing goes on.
        case list
        /// The person chooses an app.
        case choosing
        /// The question before an app is added.
        case adding(BrowserCandidate)
        /// The question before an app is taken off.
        case removing(ListedBrowser)
        /// The list is being changed.
        case changing
    }

    /// Where the sheet is.
    public private(set) var stage = Stage.list

    /// Why the last change did not happen. It is said until the person has seen it and closed the sheet, or tries
    /// something else.
    public private(set) var refusal: BrowserListRefusal?

    @ObservationIgnored private let service: (any BrowserListService)?
    @ObservationIgnored private let demo: [ListedBrowser]
    @ObservationIgnored weak var deletion: DeleteEverythingModel?
    private var refreshing = false

    var busy: Bool {
        refreshing || stage != .list
    }

    var canOpen: Bool {
        (deletion?.stage ?? .idle) == .idle && browsers != nil
    }

    var rowStatus: String? {
        guard !isDemo else { return nil }
        if deletion?.isSecondCopy == true {
            return RecordingNotice.anotherCopy.line
        }
        return deletion?.stage == .deleting ? BrowserListText.deleting : nil
    }

    /// The choice or the change under way.
    @ObservationIgnored private(set) var task: Task<Void, Never>?

    /// Counts the times the sheet closed, so that an app chosen after that is known to be of no use.
    @ObservationIgnored private var closings = 0

    /// Makes the list over the app's own.
    public init(service: any BrowserListService) {
        self.service = service
        demo = []
    }

    /// Makes demo mode's list, which can't be changed.
    public init(demo browsers: [ListedBrowser]) {
        service = nil
        demo = browsers
    }

    /// The list, or `nil` while it is not known.
    public var browsers: [ListedBrowser]? {
        guard let service else { return demo }
        return service.browsers
    }

    /// Whether the list is not there because it could not be read.
    public var isUnreadable: Bool {
        browsers == nil && service?.isUnreadable == true
    }

    /// Whether it is demo mode's list.
    public var isDemo: Bool {
        service == nil
    }

    /// Whether an app can be added or taken off now.
    public var canChange: Bool {
        service != nil && !busy && canOpen
    }

    /// The question that is asked, or `nil` when none is.
    public func question(_ context: SentenceContext) -> BrowserQuestion? {
        let context = context.reserving(browsers ?? [])
        return switch stage {
        case let .adding(app): .adding(app.name, context: context)
        case let .removing(browser): Self.name(of: browser).map { .removing($0, context: context) }
        case .list, .choosing, .changing: nil
        }
    }

    func opened() {
        guard service != nil, stage == .list else { return }
        task = Task { await refresh() }
    }

    /// The page is shown, or Sight became active with the page open.
    public func refresh() async {
        guard !refreshing, (deletion?.stage ?? .idle) == .idle, stage != .changing else { return }
        refreshing = true
        defer { refreshing = false }
        await service?.refresh()
    }

    /// Lets the person choose an app, then asks whether to add it.
    public func add() {
        guard canChange, let service else { return }
        refusal = nil
        stage = .choosing
        let opening = closings
        task = Task {
            let choice = await service.chooseApp()
            guard opening == closings else { return }
            switch choice {
            case let .app(app):
                stage = .adding(app)
            case let .refused(reason):
                refusal = reason
                stage = .list
            case nil:
                stage = .list
            }
        }
    }

    /// Asks whether to take an app off. Nothing happens for one that can't be, or that is no longer on the list.
    public func remove(_ id: ListedBrowser.ID) {
        guard canChange, let browser = browsers?.first(where: { $0.id == id }),
              browser.canRemove, Self.name(of: browser) != nil
        else { return }
        refusal = nil
        stage = .removing(browser)
    }

    /// Answers the question with no.
    public func cancel() {
        switch stage {
        case .adding, .removing: stage = .list
        case .list, .choosing, .changing: break
        }
    }

    /// Answers the question with yes.
    public func confirm() {
        guard let service else { return }
        switch stage {
        case let .adding(app): change { await service.add(app) }
        case let .removing(browser): takeOff(browser.id, through: service)
        case .list, .choosing, .changing: break
        }
    }

    /// Takes an app off as the list has it now. While the question stood it can have become the default browser, which
    /// is said, or be gone or one of Sight's own, which the list shows.
    private func takeOff(_ id: ListedBrowser.ID, through service: any BrowserListService) {
        let browser = browsers?.first { $0.id == id }
        guard let browser, browser.canRemove else {
            if let browser, browser.reason == .isDefault {
                refusal = Self.name(of: browser).map(BrowserListRefusal.isDefault)
            }
            stage = .list
            return
        }
        change { await service.remove(id) }
    }

    /// The sheet closed: what an app was being chosen in closes too, a choice or a question that stands is dropped, and
    /// a refusal that was shown is forgotten. One that comes after this is shown when the sheet opens again.
    public func closed() {
        closings += 1
        guard stage != .changing else { return }
        if stage == .choosing {
            service?.stopChoosing()
        }
        stage = .list
        refusal = nil
    }

    private func change(_ act: @escaping @MainActor () async -> BrowserListRefusal?) {
        stage = .changing
        task = Task {
            refusal = await act()
            stage = .list
        }
    }

    private static func name(of browser: ListedBrowser) -> ObservedString? {
        guard case let .app(name) = browser.name else { return nil }
        return name
    }
}
