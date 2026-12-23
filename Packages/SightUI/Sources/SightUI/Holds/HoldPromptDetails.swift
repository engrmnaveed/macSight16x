// SPDX-License-Identifier: Apache-2.0

/// What "Show details" opens under the hold prompt's footer (C1; views.md §12.13), as `SightUI` sees it.
public struct HoldPromptDetails: Sendable, Hashable {
    /// One thing Sight noticed.
    public struct Signal: Sendable, Hashable {
        /// Its words, made in `caption`.
        public let text: ActivityCellText

        /// How strong it is as a word, "Strong", or `nil` where it has none.
        public let strength: String?

        /// Makes a signal's line.
        public init(_ text: ActivityCellText, strength: String? = nil) {
            self.text = text
            self.strength = strength
        }
    }

    /// "Show details", made in `body`.
    public let show: ActivityCellText

    /// "Hide details", made in `body`.
    public let hide: ActivityCellText

    /// The whole host where the prompt shows only its end, then the address and port, each made in `data-small`, or in
    /// `caption` where it is words. None has a "?".
    public let facts: [InspectedFact]

    /// Every port, made in `caption`, where the prompt had no room for them all, or `nil`.
    public let ports: ActivityCellText?

    /// The reason's sentence, made in `caption`, or `nil`.
    public let reason: ActivityCellText?

    /// Everything Sight noticed, strongest first.
    public let signals: [Signal]

    /// Makes the details.
    public init(
        show: ActivityCellText,
        hide: ActivityCellText,
        facts: [InspectedFact],
        ports: ActivityCellText? = nil,
        reason: ActivityCellText? = nil,
        signals: [Signal] = []
    ) {
        self.show = show
        self.hide = hide
        self.facts = facts
        self.ports = ports
        self.reason = reason
        self.signals = signals
    }
}

extension HoldPromptDetails: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A placeholder. The words are never printed.
    public var description: String {
        "hold prompt details"
    }

    /// A placeholder. The words are never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping them does not print their words.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
