// SPDX-License-Identifier: Apache-2.0

extension SentenceName {
    /// The name where a sentence's actor goes: the name; "a program named …" when it reads as another; or "a program
    /// with no readable name". Capitalized when the sentence starts with it. Both forms are proposals.
    func actorPhrase(atStart: Bool) -> String {
        guard let shown else {
            return atStart ? PhraseKey.noReadableNameAtStart.text() : PhraseKey.noReadableName.text()
        }
        guard readsAsAnother else { return shown }
        return atStart ? PhraseKey.programNamedAtStart.text(shown) : PhraseKey.programNamed.text(shown)
    }

    /// The name where a destination goes: the name, or "a service with no readable name" (a proposal). A destination
    /// does not act, so a mark is not said.
    var destinationPhrase: String {
        shown ?? PhraseKey.serviceWithNoReadableName.text()
    }
}
