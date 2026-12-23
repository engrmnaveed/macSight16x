// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightUI

extension AgentWords {
    /// A cell's words from a sentence's two readings (views.md §12.3): the styled reading's text, with its names'
    /// places as the reading gives them, to draw; the plain reading's, which quotes a name where a listener needs it,
    /// for VoiceOver.
    init(_ sentence: Sentence) {
        let styled = sentence.reading(.styled)
        self.init(
            text: styled.text,
            names: styled.names.map { ActivityLine.offsets(of: $0.range, in: styled.text) },
            spoken: sentence.reading(.plain).text
        )
    }
}
