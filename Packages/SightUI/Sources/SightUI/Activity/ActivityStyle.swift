// SPDX-License-Identifier: Apache-2.0

/// How the activity timeline sets a name apart from the words around it (views.md §12.3, §13.5).
///
/// Every name a sentence gives a place for (the actor, an agent, a tool, a project, a destination) is drawn in one
/// style, from this one constant, so that a name cannot pass its words off as the sentence's, whatever its characters.
enum ActivityStyle {
    /// The sentence a name sits in: `body` (B3's `.ln`).
    static let sentence = TypeStyle.body

    /// A name: body-strong, the body's size and line height at weight 600 (the lead's ruling D5 on M2-11). A proposal,
    /// for the owner to see on screen: no frame draws a name's style.
    static let name = TypeStyle.bodyStrong
}
