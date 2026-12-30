// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The mark beside the name of an app with an agent inside (views.md §14.4): the neutral chip, with the four-point
/// spark that agents have and the words "Agent inside", and what it means as a help tag.
///
/// It is gray and never the accent, which says "this is an agent": the app is not one. The words say what the mark is,
/// so it is never told by its glyph or its color. A row reads the words as part of itself, so the chip is no element of
/// its own there.
struct AgentInsideChip: View {
    var body: some View {
        ConnectionChip(actor: .agent, text: AttributedString(AgentInsideText.mark), isNeutral: true)
            .fixedSize()
            .help(Text(verbatim: AgentInsideText.help))
    }
}

/// The words of the mark (copy guide §5).
enum AgentInsideText {
    /// "Agent inside".
    static let mark = String(
        localized: "Agent inside",
        bundle: .module,
        comment: "Mark beside the name of an app: an agent runs inside it, or it has one of its own."
    )

    /// What the mark means, where the pointer rests on it.
    static let help = String(
        localized: """
        An agent runs inside this app, or the app has one of its own. An agent Sight can tell apart has its own row. \
        Everything else is shown as the app's.
        """,
        bundle: .module,
        comment: "Help tag of the mark 'Agent inside' beside the name of an app."
    )
}
