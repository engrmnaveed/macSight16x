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
        /// The one program that made the connections, in brackets or beside "through"; the app an agent's access is
        /// inherited through ("Claude Code can read all your files through Terminal."); what an agent runs inside
        /// ("acme-api · Inside Terminal"); and an app with an agent of its own ("Cursor's own agent can't be told apart
        /// from the app.").
        case tool
        /// Where a session works: "acme-api".
        case project
        /// Where the connections went: a service, a host, or the service of "… on this Mac".
        case destination
        /// The name a connection sent that Sight can't confirm, at 16×: never where it went (the lead's ruling L7).
        case claim
    }

    /// Where a name's text came from.
    public enum Origin: Sendable, Hashable, CaseIterable {
        /// Observed: a process, app, tool or project name, or a host. Untrusted text, which the name rules read and
        /// mark ("A program named macOS" for a program that calls itself "macOS").
        case observed
        /// A data file's reader validated it: a registry entry's or a service's name.
        case dataFile
        /// A fixed word of the package's own that names the system itself: "macOS" where a sentence says the system did
        /// something, which it says only when the attribution was read from the process table as it stands. No
        /// observed text and no data file can give a name of this origin, so a view can tell the system from a program
        /// that merely calls itself by the system's name.
        case system
    }

    /// Where the name stands in the reading's text.
    public let range: Range<String.Index>

    /// What the name names.
    public let slot: Slot

    /// Where the name's text came from.
    public let origin: Origin

    /// Whether the name was observed, and so is untrusted text (`Origin.observed`).
    public var isObserved: Bool {
        origin == .observed
    }
}
