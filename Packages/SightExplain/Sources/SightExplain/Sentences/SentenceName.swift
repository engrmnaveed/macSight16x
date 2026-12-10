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
/// 1. Display cleaning (`ObservedString.displayText`, decision 37 e): control, direction and invisible characters are
///    taken out, and line breaks become spaces. For a sentence, private-use characters and the format characters
///    display cleaning keeps are taken out first, with the object replacement character, which draws nothing, and
///    blank Braille becomes a space (`forSentence(_:)`).
/// 2. Runs of white space become one space, white space at either end is dropped, and so are combining marks and
///    joiners at the start, which would otherwise attach to whatever the sentence draws before the name.
/// 3. A name with nothing readable left has no text (`isReadable` is false), and a template uses its own words.
/// 4. The name is cut to `maximumCharacters` characters, its ellipsis included, never inside a character as a person
///    sees it, and with no white space or joiner left before the ellipsis. A character of more than
///    `maximumScalarsPerCharacter` scalars, a stack of marks no script needs, ends the name where it stands. A host is
///    cut differently: from the left, at a dot, never inside its registrable domain.
/// 5. A name with any character beyond ASCII is wrapped in a first-strong isolate and a pop directional isolate, so
///    that it cannot reorder the sentence around it. Step 1 took every direction character out of the name, so the
///    name cannot break the pair. An ASCII name is left as it is.
/// 6. An observed name that reads as the product, macOS, a lead of the timeline or a registry entry it is not is
///    marked (`readsAsAnother`), so that a template can say "a program named …" (`ReservedNames`). A name is marked
///    when either its whole cleaned name (after step 2) or the text the cut leaves reads as one.
///
/// It is not `Codable`: decoding would make a name from any text, past these steps. It is not `Equatable` or
/// `Hashable` either: its text is cleaned and cut, so two different names can show alike ("Claude\u{200B}Code" and
/// "ClaudeCode", or two long names that differ past the cut). Key, group and sort by identities, never by a name.
/// Printing it gives a placeholder.
public struct SentenceName: Sendable {
    /// The most characters a name shows, its ellipsis included. A host's registrable domain may be longer, and is
    /// then shown whole.
    public static let maximumCharacters = 40

    /// The most Unicode scalars one character may have: more than any letter or emoji needs (the longest emoji
    /// sequences have about a dozen), and room for a letter and the 30 combining marks in a row that Unicode's
    /// stream-safe text format allows (UAX #15).
    public static let maximumScalarsPerCharacter = 32

    /// The name as a sentence shows it, its isolates and ellipsis included, or `nil` when nothing readable is left.
    let shown: String?

    /// Whether the name reads as the product, macOS, a lead of the timeline or a registry entry it is not.
    public let readsAsAnother: Bool

    /// Whether anything readable is left of the name.
    public var isReadable: Bool {
        shown != nil
    }

    init(shown: String?, readsAsAnother: Bool) {
        self.shown = shown
        self.readsAsAnother = readsAsAnother && shown != nil
    }
}

public extension SentenceName {
    /// A process, app or project name as it was observed, marked if it reads as one of `reserved`.
    init(observed text: ObservedString, reserved: ReservedNames) {
        guard let readable = Self.readable(text) else {
            self.init(shown: nil, readsAsAnother: false)
            return
        }
        let (kept, isCut) = Self.cut(readable)
        // The whole cleaned name and the text the cut leaves are both checked: padding that draws as something can push
        // the rest of a word past the cut, and the sentence shows only what is left.
        let readsAsAnother = reserved.isReadAs(readable) || kept.map(reserved.isReadAs) == true
        self.init(shown: kept.map { Self.isolated($0, isCut: isCut) }, readsAsAnother: readsAsAnother)
    }

    /// The name of an entry of the agent registry, which the registry's reader validated. It is never marked, against
    /// the registry or the fixed names: it is the name the registry gives that entry, reviewed with the file.
    init(agent entry: RegistryEntry) {
        self.init(validated: entry.name)
    }
}

extension SentenceName {
    /// A name a data file's reader already validated, such as a registry entry's or, from M2-09, a service's in the
    /// destination knowledge base. It goes through every step but the mark.
    ///
    /// Internal, so that no caller can pass text that no reader checked. The public forms take the validated type:
    /// `init(agent:)` takes the registry's entry, and `init(service:)` takes a `ServiceName`, which only the knowledge
    /// base's reader will be able to make (M2-09).
    init(validated text: ObservedString) {
        guard let readable = Self.readable(text) else {
            self.init(shown: nil, readsAsAnother: false)
            return
        }
        let (kept, isCut) = Self.cut(readable)
        self.init(shown: kept.map { Self.isolated($0, isCut: isCut) }, readsAsAnother: false)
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
