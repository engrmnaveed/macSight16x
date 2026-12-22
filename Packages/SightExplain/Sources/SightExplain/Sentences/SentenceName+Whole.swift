// SPDX-License-Identifier: Apache-2.0

import SightCore

extension SentenceName {
    /// Observed text shown whole, for a field it has to itself: a program's path or a signature's identifier at 16×,
    /// where the part a cut would take away can be the part that matters.
    ///
    /// It goes through the display steps every name does (1 to 3 and 5: nothing invisible, no direction or private-use
    /// character, no line break, an isolate pair when it is not all ASCII), and is not cut for its length or before a
    /// quotation mark (step 4). It shows an ellipsis only where the text was already cut when it was read
    /// (`ObservedString.isTruncated`) or a character is a stack of marks no script needs.
    ///
    /// Because its quotation marks are kept, it must never stand beside a sentence's words, which it could then
    /// imitate: `placedAlone(_:)` is its one use.
    init(whole text: ObservedString) {
        let readable = Self.readable(text)
        self.init(
            shown: readable.map { Self.isolated($0.text, isCut: $0.endsEarly || text.isTruncated) },
            readsAsAnother: false,
            isObserved: true
        )
    }
}
