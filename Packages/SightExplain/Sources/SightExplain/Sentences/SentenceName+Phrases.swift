// SPDX-License-Identifier: Apache-2.0

import SightCore

extension SentenceName {
    /// Only the macOS subtotal may bear its bare title. Keep all other observed names for the list's usual display.
    public static func vitalsName(_ name: ObservedString) -> ObservedString {
        guard let readable = readable(name),
              ReservedNames.words(readable.text).map(\.text).joined() == systemTitle else { return name }
        let observed = SentenceName(observed: name, reserved: .withoutRegistry)
        return ObservedString(Sentence(body: observed.actorPhrase(atStart: true, slot: .actor)).text)
    }

    private static let systemTitle = ReservedNames.words(Sentence.macOSTitle.text).map(\.text).joined()

    /// The name's shown text between the markers that say where it stands, what it names, whether it was observed and
    /// whether each reading puts it in the package's quotation marks (`NameMarker`), or `nil` when nothing readable is
    /// left. A name inside the package's brackets (`bracketed`) is quoted in neither reading: the rulings N2 and G2 on
    /// M2-10 quote a name only where it stands outside them.
    func placed(_ slot: NameSpan.Slot, bracketed: Bool) -> String? {
        guard let shown else { return nil }
        let start = NameMarker.Start(
            slot: slot,
            origin: isObserved ? .observed : .dataFile,
            isQuotedInStyledText: isQuoted && !bracketed,
            isQuotedInPlainText: isQuotedInPlainText && !bracketed
        )
        return String(start.scalar) + shown + String(NameMarker.end)
    }

    /// The name where a sentence's actor goes, or wherever else it stands outside the package's own brackets (the agent
    /// in "a tool … ran (…)", the tool beside "through"): the name, which a reading puts in the package's quotation
    /// marks as `placed(_:bracketed:)` says; "a program named …" when it reads as another; or "a program with no
    /// readable name". Capitalized when the sentence starts with it. The marks stand outside the name's isolate and
    /// inside "a program named". All forms are proposals.
    func actorPhrase(atStart: Bool, slot: NameSpan.Slot) -> String {
        guard let name = placed(slot, bracketed: false) else {
            return atStart ? PhraseKey.noReadableNameAtStart.text() : PhraseKey.noReadableName.text()
        }
        guard readsAsAnother else { return name }
        return atStart ? PhraseKey.programNamedAtStart.text(name) : PhraseKey.programNamed.text(name)
    }

    /// The name inside the package's own brackets ("A tool Claude Code ran (npx)"): as `actorPhrase(atStart:slot:)`
    /// puts it inside a sentence, but never in quotation marks, which the rulings ask for only outside the brackets.
    func bracketedPhrase(slot: NameSpan.Slot) -> String {
        guard let name = placed(slot, bracketed: true) else { return PhraseKey.noReadableName.text() }
        return readsAsAnother ? PhraseKey.programNamed.text(name) : name
    }

    /// The name where a destination goes: the name, or "a service with no readable name" (a proposal). A destination
    /// does not act, so a mark is not said. `bracketed` when the name stands inside the package's brackets ("an
    /// address Sight doesn't recognize (anthropic)").
    func destinationPhrase(bracketed: Bool = false) -> String {
        placed(.destination, bracketed: bracketed) ?? PhraseKey.serviceWithNoReadableName.text()
    }
}
