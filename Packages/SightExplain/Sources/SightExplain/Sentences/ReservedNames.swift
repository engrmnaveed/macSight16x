// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

/// The names an observed name must not pass for: the product's, macOS, the leads of the timeline and the status
/// sentences, and every name in the agent registry.
///
/// A name reads as a reserved one when, read as words, it is that name or starts with that name's words: the words
/// are the runs of letters and digits once compatibility forms (full-width and circled letters among them), letter
/// case and accents are folded, so spacing and punctuation do not count. "mac os", "MacOS", "ｍａｃＯＳ" and "ⓂacOS"
/// read as macOS; "Example Agent Helper" and
/// "Stopped: …" read as the registry's "Example Agent" and the lead "Stopped:"; "Sightseeing" does not read as Sight.
/// This is wider than the registry's own test for two entries with one name (canonical equivalence, actors-and-agents
/// §3), on purpose: a mark never hides a name and is always true of the program, so marking too many costs words,
/// and marking too few could let a sentence say who did something falsely.
///
/// Stated limits: a letter of another script that looks like a Latin one (a Cyrillic "а"), a letter with no
/// decomposition (ø is not o and a mark), digits for letters, and a reserved name inside a longer one are not caught.
/// Such a name is still cleaned, cut and, if it is not ASCII, isolated.
public struct ReservedNames: Sendable {
    /// Each reserved name as the words it reads as.
    let names: [[String]]

    init(names: [String]) {
        self.names = names.map(Self.words).filter { !$0.isEmpty }
    }

    /// The fixed names, and the name of every entry of `registry`: agents, bots and apps alike.
    public init(registry: AgentRegistry) {
        self.init(names: Self.fixed + registry.entries.map(\.name.untrusted))
    }

    /// The fixed names alone, for when no registry could be read.
    public static let withoutRegistry = ReservedNames(names: fixed)

    /// The product's two names, macOS, and the leads of the copy guide's §3 and §4 ("New:", "Held:", "Stopped:",
    /// "Busy:"), so that a name cannot start a sentence as a lead does.
    static let fixed = [SightProduct.name, SightProduct.shortName, "macOS", "New", "Held", "Stopped", "Busy"]

    /// Whether `text` reads as a reserved name: the same words run together, or that name's words and then more.
    func isReadAs(_ text: String) -> Bool {
        let words = Self.words(text)
        guard !words.isEmpty else { return false }
        let joined = words.joined()
        return names.contains { name in
            name.joined() == joined || words.starts(with: name)
        }
    }

    /// The words a name reads as: runs of letters and digits, folded for compatibility forms, which include width,
    /// then for case and accents.
    static func words(_ text: String) -> [String] {
        let folded = text.precomposedStringWithCompatibilityMapping
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        var words: [String] = []
        var word = String.UnicodeScalarView()
        for scalar in folded.unicodeScalars {
            if scalar.properties.isAlphabetic || scalar.properties.numericType != nil {
                word.append(scalar)
            } else if !word.isEmpty {
                words.append(String(word))
                word = String.UnicodeScalarView()
            }
        }
        if !word.isEmpty {
            words.append(String(word))
        }
        return words
    }
}
