// SPDX-License-Identifier: Apache-2.0

/// What "What is this?" says: its name and the words it opens.
public struct ActivityExplanation: Sendable, Hashable {
    /// The button's name, read by VoiceOver and shown as its help tag ("What is New?").
    public let name: String

    /// The explanation it opens.
    public let text: String

    /// Makes an explanation from its question and its answer.
    public init(name: String, text: String) {
        self.name = name
        self.text = text
    }
}
