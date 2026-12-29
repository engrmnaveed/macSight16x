// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

public extension SentenceContext {
    /// This context for the words about a list of browsers. The name of each browser on it that Sight knows by its
    /// signature is reserved too, so that an app which only calls itself so is "A program named …" beside it.
    ///
    /// It is for the list alone. Elsewhere nothing tells the browser itself from such an app by a name, and the browser
    /// would be the one called "A program named Safari".
    func reserving(_ browsers: [ListedBrowser]) -> SentenceContext {
        let known = browsers.compactMap { browser -> BrowserEntry? in
            guard case let .known(entry) = browser.name else { return nil }
            return entry
        }
        guard !known.isEmpty else { return self }
        return SentenceContext(reserved: reserved.with(known), suffixes: suffixes, formatter: formatter)
    }
}
