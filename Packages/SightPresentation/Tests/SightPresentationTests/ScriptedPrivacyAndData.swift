// SPDX-License-Identifier: Apache-2.0

import Observation
import SightCore
import SightExplain
@testable import SightPresentation

/// A gate that a scripted part's calls go through: open, or held until the test lets the call go.
@MainActor
final class CallGate {
    private var isHeld = false
    private var waiting: CheckedContinuation<Void, Never>?
    private var watcher: CheckedContinuation<Void, Never>?

    /// Has the next call wait until `letGo()`.
    func hold() {
        isHeld = true
    }

    /// Returns once a held call waits.
    func began() async {
        guard waiting == nil else { return }
        await withCheckedContinuation { watcher = $0 }
    }

    /// Lets the held call go on.
    func letGo() {
        waiting?.resume()
        waiting = nil
    }

    func pass() async {
        guard isHeld else { return }
        isHeld = false
        await withCheckedContinuation { continuation in
            waiting = continuation
            watcher?.resume()
            watcher = nil
        }
    }
}

/// The record as a test plays it. Nothing here reaches a file.
@MainActor
@Observable
final class ScriptedEraser: RecordEraser {
    var standing: RecordStanding

    /// How the record stands after the next erase, or `nil` for one that deletes nothing.
    @ObservationIgnored var afterErasing: RecordStanding?

    /// Why an erase that deletes nothing does not.
    @ObservationIgnored var failure = EraseFailure.other

    @ObservationIgnored let gate = CallGate()
    @ObservationIgnored private(set) var erasures = 0
    @ObservationIgnored private(set) var looks = 0

    init(_ standing: RecordStanding, afterErasing: RecordStanding? = nil) {
        self.standing = standing
        self.afterErasing = afterErasing
    }

    func refresh() async {
        looks += 1
    }

    func erase() async -> EraseFailure? {
        erasures += 1
        await gate.pass()
        guard let afterErasing else { return failure }
        standing = afterErasing
        return nil
    }
}

/// The list of browsers as a test plays it. Nothing here opens a panel or reads an app.
@MainActor
@Observable
final class ScriptedBrowserList: BrowserListService {
    /// A call other than a look.
    enum Call: Hashable {
        case choose
        case stopChoosing
        case add(BrowserCandidate)
        case remove(ListedBrowser.ID)
    }

    var browsers: [ListedBrowser]?
    var isUnreadable = false

    /// What the person chooses next, or `nil` when they choose nothing.
    @ObservationIgnored var choice: BrowserChoice?

    /// Why the next change does not happen, or `nil` when it does.
    @ObservationIgnored var refusal: BrowserListRefusal?

    @ObservationIgnored let gate = CallGate()
    @ObservationIgnored private(set) var calls: [Call] = []
    @ObservationIgnored private(set) var looks = 0

    /// How many panels stand open, and the most that did at once.
    @ObservationIgnored private(set) var panels = 0
    @ObservationIgnored private(set) var mostPanels = 0

    init(_ browsers: [ListedBrowser]?) {
        self.browsers = browsers
    }

    func refresh() async {
        looks += 1
    }

    /// Gives the choice also where the panel was closed meanwhile, as when the person chose in the same moment.
    func chooseApp() async -> BrowserChoice? {
        calls.append(.choose)
        let choice = choice
        let before = calls.count
        panels += 1
        mostPanels = max(mostPanels, panels)
        await gate.pass()
        if !calls.dropFirst(before).contains(.stopChoosing) {
            panels -= 1
        }
        return choice
    }

    func stopChoosing() {
        calls.append(.stopChoosing)
        panels = 0
        gate.letGo()
    }

    func add(_ app: BrowserCandidate) async -> BrowserListRefusal? {
        calls.append(.add(app))
        await gate.pass()
        guard refusal == nil else { return refusal }
        browsers?.append(ListedBrowser(
            id: .init(Int64(100 + app.number)), name: .app(app.name), reason: .added, clearing: .underWay
        ))
        return nil
    }

    func remove(_ id: ListedBrowser.ID) async -> BrowserListRefusal? {
        calls.append(.remove(id))
        await gate.pass()
        guard refusal == nil else { return refusal }
        browsers?.removeAll { $0.id == id }
        return nil
    }
}
