// SPDX-License-Identifier: Apache-2.0

/// What changes on the hold prompt while one hold waits, apart from its words (views.md §12.13): the countdown, the
/// step for the scope, and the lines about what the person did or cannot do now.
public struct HoldPromptState: Sendable, Hashable {
    /// "Stops by itself in 0:24", made in `caption`. It is drawn once, on the strip.
    public var countdown: ActivityCellText

    /// That an answer does not count now, and why, made in `caption`: one line, or `nil` while every answer counts. Its
    /// place above the answers is always there, so that nothing moves when it comes or goes.
    public var heldBack: ActivityCellText?

    /// Whether the step for the scope stands in place of the answers.
    public var isAddingToScope: Bool

    /// What came of an earlier answer, that the step says something new, and that the prompt keeps changing
    /// (`HoldPanel.lines`), each made in `body`, in the order they are read. Most often there is none.
    public var lines: [ActivityCellText]

    /// Makes a state.
    public init(
        countdown: ActivityCellText,
        heldBack: ActivityCellText? = nil,
        isAddingToScope: Bool = false,
        lines: [ActivityCellText] = []
    ) {
        self.countdown = countdown
        self.heldBack = heldBack
        self.isAddingToScope = isAddingToScope
        self.lines = lines
    }
}

extension HoldPromptState: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A placeholder. The words are never printed.
    public var description: String {
        "hold prompt state"
    }

    /// A placeholder. The words are never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping it does not print its words.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
