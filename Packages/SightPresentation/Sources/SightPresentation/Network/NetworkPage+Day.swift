// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightUI

extension NetworkPage {
    /// The page of a day that was read: which of F4's states it is in, by one rule (views.md §15.5).
    ///
    /// 1. A day with a place in it is a list, whether it has a sentence or not, and whether its places are listed or
    ///    only counted.
    /// 2. A day with none is empty, in the words of its first sentence, which says "Nothing yet." only where every
    ///    connection would have been told of (`LedgerSummary`).
    /// 3. A day with none and no sentence is one that nothing was watching: "Connections aren't visible yet."
    ///
    /// `covers` is whose processes the day's connections were read of, where a list or an empty day has to say it.
    init(
        day: LedgerSummary?,
        card: NetworkList.Card,
        recording: RecordingNotice? = nil,
        fold: NetworkFold?,
        notListed: [String],
        isOffline: Bool,
        covers: ProcessList.Scope? = nil
    ) {
        let notes = [recording?.line].compactMap(\.self) + (day?.notes.map(\.text) ?? [])
        if !card.isEmpty || !notListed.isEmpty {
            self = .list(NetworkList(
                headline: day?.headline?.text,
                stopped: day?.stopped?.text,
                notes: notes,
                card: card,
                fold: fold,
                notListed: notListed,
                closing: day?.closing?.text,
                covers: covers,
                isOffline: isOffline
            ))
        } else if let recording {
            self = .unavailable(NetworkUnavailable(title: recording.title, detail: recording.detail))
        } else if let headline = day?.headline {
            self = .empty(NetworkEmpty(
                title: headline.text, detail: day?.closing?.text, notes: notes, covers: covers, isOffline: isOffline
            ))
        } else {
            self = .unavailable(NetworkUnavailable(.notVisibleYet))
        }
    }
}

extension NetworkFold {
    /// The card's last line, or `nil` when every row the day has shows.
    init?(footer: Sentence?, showAll: Sentence?) {
        guard let footer else { return nil }
        self.init(words: footer.text, showAll: showAll?.text)
    }
}

extension NetworkUnavailable {
    /// A notice that stands in place of the whole page.
    init(_ notice: LedgerNotice) {
        self.init(title: notice.title.text, detail: notice.detail?.text)
    }
}
