// SPDX-License-Identifier: Apache-2.0

extension SentenceName {
    /// The name where a sentence's actor goes, or wherever else it stands outside the package's own brackets (the agent
    /// in "a tool … ran (…)", the tool beside "through"): the name, inside the package's quotation marks when it holds
    /// sentence punctuation (`isQuoted`, the lead's ruling N2 on M2-10); "a program named …" when it reads as another;
    /// or "a program with no readable name". Capitalized when the sentence starts with it. The marks stand outside the
    /// name's isolate and inside "a program named". All forms are proposals.
    func actorPhrase(atStart: Bool) -> String {
        guard let shown else {
            return atStart ? PhraseKey.noReadableNameAtStart.text() : PhraseKey.noReadableName.text()
        }
        let name = isQuoted ? PhraseKey.quoted.text(shown) : shown
        guard readsAsAnother else { return name }
        return atStart ? PhraseKey.programNamedAtStart.text(name) : PhraseKey.programNamed.text(name)
    }

    /// The name inside the package's own brackets ("A tool Claude Code ran (npx)"): as `actorPhrase(atStart:)` puts
    /// it inside a sentence, but never in quotation marks, which N2 asks for only outside the brackets.
    var bracketedPhrase: String {
        SentenceName(shown: shown, readsAsAnother: readsAsAnother, marks: marks).actorPhrase(atStart: false)
    }

    /// The name where a destination goes: the name, or "a service with no readable name" (a proposal). A destination
    /// does not act, so a mark is not said.
    var destinationPhrase: String {
        shown ?? PhraseKey.serviceWithNoReadableName.text()
    }
}
