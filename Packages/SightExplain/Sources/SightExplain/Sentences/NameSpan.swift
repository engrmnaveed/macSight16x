// SPDX-License-Identifier: Apache-2.0

/// Where a name stands in one reading of a sentence (`SentenceReading`), what it names and where it came from (the
/// lead's ruling G1 on M2-10).
///
/// The range covers the name as the sentence shows it, its isolate pair and the ellipsis of a cut name included, and
/// never the words around it ("a program named"), the package's quotation marks or its brackets. It falls on character
/// boundaries of the reading's text.
public struct NameSpan: Sendable, Hashable {
    /// What a name names in a sentence.
    public enum Slot: Sendable, Hashable, CaseIterable {
        /// Whoever the sentence says did something: "Claude Code sent 2.1 MB to GitHub.", "Stopped 1 connection from
        /// Claude Code.", "Claude Code started working in acme-api.".
        case actor
        /// An agent named where the sentence does not say it did something: in "a tool … ran (…)", "a program left
        /// over from …'s session", "a program from …'s session", and as the owner of a scope ("You added it to Claude
        /// Code's scope.").
        case agent
        /// The one program that made the connections, in brackets or beside "through"; and the app an agent's access
        /// is inherited through ("Claude Code can read all your files through Terminal.").
        case tool
        /// Where a session works: "acme-api".
        case project
        /// Where the connections went: a service, a host, or the service of "… on this Mac".
        case destination
        /// The name a connection sent that Sight can't confirm, at 16×: never where it went (the lead's ruling L7).
        case claim
    }

    /// Where the name stands in the reading's text.
    public let range: Range<String.Index>

    /// What the name names.
    public let slot: Slot

    /// Whether the name was observed (a process, app, tool or project name, or a host), and so is untrusted text;
    /// otherwise a data file's reader validated it (a registry entry's or a service's name).
    public let isObserved: Bool
}
