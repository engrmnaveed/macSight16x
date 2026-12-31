// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore
import SightNet

/// A name as it may stand in a sentence: the only way a name enters one.
///
/// It is made from observed text (a process, app or project name, `init(observed:reserved:)`), from a host name
/// (`init(host:suffixes:)`), or from a name a data file already validated (`init(agent:)`); never from a plain
/// `String`. Every name goes through the same steps:
///
/// 1. Display cleaning (`ObservedString.untrustedForSentence`, decision 37 e) leaves marks for step 4. It removes
///    control, direction and invisible characters and turns line breaks into spaces. Private-use characters and the
///    format characters display cleaning keeps are taken out first, with the object replacement character, which
///    draws nothing, and blank Braille becomes a space (`forSentence(_:)`).
/// 2. Runs of white space become one space (U+0020), white space at either end is dropped, and so are combining marks
///    and joiners at the start, which would otherwise attach to whatever the sentence draws before the name, and
///    after white space, where they would draw on the space (a comma below as a comma, a double line above as a
///    quotation mark; the lead's ruling G3 on M2-10).
/// 3. A name with nothing readable left has no text (`isReadable` is false), and a template uses its own words.
/// 4. Quotation marks at the name's start are passed over, and the name is cut before its next quotation mark of any
///    kind (an apostrophe alone with a letter or a digit directly on each side, as in "Bob's", is not one), so that its
/// own marks
///    cannot imitate the quotation marks a sentence puts around a name (the lead's rulings N3 and G6 on M2-10). Then it
///    is cut to `maximumCharacters` characters, its ellipsis included, never inside a character as a person sees it.
///    A letter with more marks than one of any script needs, which would draw over the lines above and below, ends the
///    name where it stands (`isStack`, `SentenceName+Stacks.swift`). Any cut leaves no white space, joiner or
///    quotation mark before the ellipsis, which a name changed for any reason shows, so a name is never changed
///    without it. A name of quotation marks alone has no text, as in step 3. A host is cut differently: from the left,
///    at a dot, never inside its registrable domain. `SentenceName+Marks.swift` states the classes of characters this
///    step and step 7 read.
/// 5. A name with any character beyond ASCII is wrapped in a first-strong isolate and a pop directional isolate, so
///    that it cannot reorder the sentence around it. Step 1 took every direction character out of the name, so the
///    name cannot break the pair. An ASCII name is left as it is.
/// 6. An observed name that reads as the product, macOS, a lead of the timeline, the reader or a registry entry it is
///    not is marked (`readsAsAnother`), so that a template can say "a program named …" (`ReservedNames`). A name is
///    marked when either its whole cleaned name (after step 2) or the text the cut leaves reads as one.
/// 7. What the name holds of brackets (in its readable text), quotation marks (before which step 4 cut it) and
///    punctuation followed by a space or ending it (in what it shows; by category, the lead's ruling G4) is kept
///    (`marks`), for the slots that read it: an observed name with such punctuation stands in the package's own
///    quotation marks in both readings wherever it stands outside the package's brackets, the session's project
///    included (`isQuoted`, rulings N2 and G4), and in the plain reading so does an observed name of more than one word
///    (`isQuotedInPlainText`, ruling G2); a name with a bracket is kept from beside the package's brackets and
///    "through" (N4), and a scope's owner with any of them is not named (N5).
///
/// It is not `Codable`: decoding would make a name from any text, past these steps. It is not `Equatable` or
/// `Hashable` either: its text is cleaned and cut, so two different names can show alike ("Claude\u{200B}Code" and
/// "ClaudeCode", or two long names that differ past the cut). Key, group and sort by identities, never by a name.
/// Printing it gives a placeholder.
public struct SentenceName: Sendable {
    /// The most characters a name shows, its ellipsis included. A host's registrable domain may be longer, and is
    /// then shown whole.
    public static let maximumCharacters = 40

    /// The most Unicode scalars one character may have, whatever they are: more than any letter or emoji needs (the
    /// longest emoji sequences have about a dozen). The marks of one letter have closer limits
    /// (`SentenceName+Stacks.swift`); this one bounds what they do not count, such as spacing marks and joined
    /// letters.
    public static let maximumScalarsPerCharacter = 32

    /// The name as a sentence shows it, its isolates and ellipsis included, or `nil` when nothing readable is left.
    let shown: String?

    /// Whether the name reads as the product, macOS, a lead of the timeline, the reader or a registry entry it is not.
    public let readsAsAnother: Bool

    /// Whether the name was observed (a process, app, tool or project name, or a host), and so is untrusted text;
    /// otherwise a data file's reader validated it.
    let isObserved: Bool

    /// Whether both readings show the name inside the package's quotation marks where it stands outside the package's
    /// brackets: an observed name whose shown text holds punctuation followed by a space or ending it (the lead's
    /// rulings N2 and G4 on M2-10).
    let isQuoted: Bool

    /// Whether the plain reading shows the name inside the package's quotation marks where it stands outside the
    /// package's brackets: an observed name that `isQuoted`, or whose shown text is of more than one word, that is,
    /// holds a space (ruling G2; step 2 made every run of white space one U+0020).
    let isQuotedInPlainText: Bool

    /// What the name holds of brackets, quotation marks and punctuation (step 7).
    let marks: Marks

    /// Whether anything readable is left of the name.
    public var isReadable: Bool {
        shown != nil
    }

    /// Whether the name may stand as a scope's owner ("You added it to Claude Code's scope."): something is left to
    /// show, it reads as no other, and it holds no bracket, quotation mark or punctuation (the lead's rulings N5 and G4
    /// on M2-10). Otherwise the sentence says "its scope".
    var standsAsOwner: Bool {
        shown != nil && !readsAsAnother && !marks.bracket && !marks.quotationMark && !marks.sentencePunctuation
    }

    init(
        shown: String?,
        readsAsAnother: Bool,
        isObserved: Bool,
        isQuoted: Bool = false,
        isQuotedInPlainText: Bool = false,
        marks: Marks = .none
    ) {
        self.shown = shown
        self.readsAsAnother = readsAsAnother && shown != nil
        self.isObserved = isObserved
        self.isQuoted = isQuoted && shown != nil
        self.isQuotedInPlainText = (isQuoted || isQuotedInPlainText) && shown != nil
        self.marks = marks
    }
}

public extension SentenceName {
    /// A process, app or project name as it was observed, marked if it reads as one of `reserved`, and quoted where it
    /// stands outside brackets: in both readings if it shows punctuation, in the plain one also if it is of more than
    /// one word.
    init(observed text: ObservedString, reserved: ReservedNames) {
        guard let readable = Self.readable(text) else {
            self.init(shown: nil, readsAsAnother: false, isObserved: true)
            return
        }
        let kept = Self.cut(readable)
        let marks = Self.marks(of: readable, kept)
        // The whole cleaned name and the text the cut leaves are both checked: padding that draws as something can push
        // the rest of a word past the cut, and the sentence shows only what is left.
        let readsAsAnother = reserved.isReadAs(readable.text) || kept.text.map(reserved.isReadAs) == true
        self.init(
            shown: kept.text.map { Self.isolated($0, isCut: kept.isCut) },
            readsAsAnother: readsAsAnother,
            isObserved: true,
            isQuoted: marks.sentencePunctuation,
            isQuotedInPlainText: kept.text?.unicodeScalars.contains(" ") == true,
            marks: marks
        )
    }

    /// The name of an entry of the agent registry, which the registry's reader validated. It is never marked, against
    /// the registry or the fixed names: it is the name the registry gives that entry, reviewed with the file.
    init(agent entry: RegistryEntry) {
        self.init(validated: entry.name)
    }

    /// The name of a browser of Sight's own list, which the list's reader validated. It is never marked, as an entry of
    /// the registry is not.
    init(browser entry: BrowserEntry) {
        self.init(validated: entry.name)
    }
}

extension SentenceName {
    /// A name a data file's reader already validated, such as a registry entry's or, from M2-09, a service's in the
    /// destination knowledge base. It goes through every step but the mark and the quotation marks around it, which
    /// are for observed names; it is still cut before a quotation mark, and its marks are kept for the slots that read
    /// them.
    ///
    /// Internal, so that no caller can pass text that no reader checked. The public forms take the validated type:
    /// `init(agent:)` takes the registry's entry, and `init(service:)` takes a `ServiceName`, which only the knowledge
    /// base's reader will be able to make (M2-09).
    init(validated text: ObservedString) {
        guard let readable = Self.readable(text) else {
            self.init(shown: nil, readsAsAnother: false, isObserved: false)
            return
        }
        let kept = Self.cut(readable)
        self.init(
            shown: kept.text.map { Self.isolated($0, isCut: kept.isCut) },
            readsAsAnother: false,
            isObserved: false,
            marks: Self.marks(of: readable, kept)
        )
    }

    /// Step 7: what a readable name holds of brackets, quotation marks and punctuation, the last read in the text the
    /// cut kept.
    static func marks(of readable: Readable, _ kept: Kept) -> Marks {
        Marks(
            bracket: holdsBracket(readable.text),
            quotationMark: kept.atQuotationMark,
            sentencePunctuation: kept.text.map(holdsSentencePunctuation) ?? false
        )
    }
}

extension SentenceName: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A fixed placeholder. The name is never printed.
    public var description: String {
        "<sentence name>"
    }

    /// A fixed placeholder. The name is never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a value does not print the name.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
