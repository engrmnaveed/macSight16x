// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What the hold prompt's controls do, each a callback the panel gives. Every one is told the hold its control was
/// drawn for, so a press that comes after the prompt has changed is told apart (views.md §12.12). Whether a press
/// counts is not the view's to say.
public struct HoldPromptActions: Sendable {
    /// A press on an answer.
    public var answer: @MainActor (HoldPromptContent.Answer, HoldID) -> Void

    /// A press on "Add to scope…", with `true`, or on "Back", with `false`.
    public var setAddingToScope: @MainActor (Bool, HoldID) -> Void

    /// A press on the pause.
    public var pause: @MainActor (HoldID) -> Void

    /// Makes the callbacks.
    public init(
        answer: @escaping @MainActor (HoldPromptContent.Answer, HoldID) -> Void,
        setAddingToScope: @escaping @MainActor (Bool, HoldID) -> Void,
        pause: @escaping @MainActor (HoldID) -> Void
    ) {
        self.answer = answer
        self.setAddingToScope = setAddingToScope
        self.pause = pause
    }
}
