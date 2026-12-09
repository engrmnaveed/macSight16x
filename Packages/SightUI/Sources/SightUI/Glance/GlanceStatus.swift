// SPDX-License-Identifier: Apache-2.0

/// The two lines at the top of Glance: the status sentence and an optional short second line (copy guide §4).
///
/// A sentence that says what is happening is composed outside `SightUI` (by `SightExplain`, from the copy guide's
/// patterns) and passed in; Glance draws it as given. So "All quiet.", "2 agents working." and "This Mac is
/// offline." are inputs here, never composed here.
public struct GlanceStatus: Sendable, Codable, Hashable {
    /// The sentence, in `heading`: "All quiet."
    public let sentence: String

    /// The second line, in `caption`, or `nil` for none: "2 agents working.", "This Mac is offline."
    public let detail: String?

    /// Makes the two lines.
    public init(sentence: String, detail: String?) {
        self.sentence = sentence
        self.detail = detail
    }
}
