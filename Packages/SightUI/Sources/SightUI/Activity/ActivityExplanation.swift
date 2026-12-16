// SPDX-License-Identifier: Apache-2.0

/// What "What is this?" says: its name and the words it opens.
struct ActivityExplanation: Hashable {
    /// The button's name, read by VoiceOver and shown as its help tag ("What is New?").
    let name: String
    /// The explanation it opens.
    let text: String
}
