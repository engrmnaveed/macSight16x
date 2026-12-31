// SPDX-License-Identifier: Apache-2.0

import Foundation
import Observation
import SightCore
import SightExplain

/// The row "Delete everything" and its question (E5, M6-16; docs/engineering/views.md §20.3).
///
/// Nothing is deleted before the question is answered, and one answer deletes once, however often its button is
/// pressed. A deletion that began goes on when the window closes. The row can be used while Sight still clears what
/// was deleted earlier: where there is no room to clear one app's past, deleting everything is a way out.
@MainActor
@Observable
public final class DeleteEverythingModel {
    /// Where the row is.
    public enum Stage: Sendable, Hashable, CaseIterable {
        /// Nothing goes on.
        case idle
        /// The question is asked.
        case asking
        /// It is being deleted.
        case deleting
    }

    /// Where the row is.
    public private(set) var stage = Stage.idle

    /// Why the last try deleted nothing, or `nil` when it did not fail. It is said until the person has seen it and
    /// closed the window, or tries again.
    public private(set) var failure: EraseFailure?

    @ObservationIgnored private let eraser: (any RecordEraser)?
    @ObservationIgnored private let browsers: BrowserListModel?

    /// The deletion under way.
    @ObservationIgnored private(set) var task: Task<Void, Never>?

    /// Makes the row, or demo mode's, which deletes nothing, when there is no eraser.
    public init(eraser: (any RecordEraser)?, browsers: BrowserListModel? = nil) {
        self.eraser = eraser
        self.browsers = browsers
        browsers?.deletion = self
    }

    /// An uninstall must also wait for a confirmed change still queued on the main actor.
    public var pendingChange: Task<Void, Never>? {
        if stage == .deleting {
            return task
        }
        return browsers?.stage == .changing ? browsers?.task : nil
    }

    /// Whether the row's button can be pressed.
    public var canAsk: Bool {
        stage == .idle && isOpen && browsers?.busy != true
    }

    /// The row's line, or `nil` where there is nothing to say.
    public func line(now: Date, formatter: SightFormatter) -> String? {
        guard let eraser else { return DeleteEverythingText.demoMode }
        guard stage != .deleting else { return DeleteEverythingText.deleting }
        if let failure, isOpen {
            return failure.text
        }
        return DeleteEverythingText.line(eraser.standing, now: now, formatter: formatter)
    }

    /// The page is shown, or Sight became active with the page open. While everything is being deleted nothing is
    /// asked: how the record stands is known once that is over, and the page can be opened again in the middle.
    public func refresh() async {
        guard stage != .deleting else { return }
        await eraser?.refresh()
    }

    /// Asks the question.
    public func ask() {
        guard canAsk else { return }
        stage = .asking
    }

    /// Answers the question with no.
    public func cancel() {
        guard stage == .asking else { return }
        stage = .idle
    }

    /// Answers the question with yes. Where the record is no longer open by then, nothing is tried, and the row says
    /// how it stands.
    public func confirm() {
        guard stage == .asking else { return }
        guard let eraser, isOpen else {
            stage = .idle
            return
        }
        stage = .deleting
        failure = nil
        task = Task {
            failure = await eraser.erase()
            stage = .idle
        }
    }

    /// The window closed: a question that stands is not answered, and a failure that was shown is forgotten. One that
    /// comes after this is shown when the window opens again.
    public func closed() {
        cancel()
        guard stage == .idle else { return }
        failure = nil
    }

    var isSecondCopy: Bool {
        eraser?.standing == .anotherCopy
    }

    private var isOpen: Bool {
        guard case .open? = eraser?.standing else { return false }
        return true
    }
}
