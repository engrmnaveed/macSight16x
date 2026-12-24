// SPDX-License-Identifier: Apache-2.0

import SightCore

public extension Sentence {
    /// One burst's line (copy guide §3), at a depth, or `nil` for a flowing or stopped burst left with no connection
    /// (every one moved to the burst of another key).
    ///
    /// - 1×: the guide's sentences. "Claude Code is talking to Anthropic.", "Cursor received 4.1 MB from GitHub.",
    ///   "Claude Code downloaded 38 MB from npm.", "New: a tool Claude Code ran (npx) contacted Toolchain telemetry for
    ///   the first time.", "Held: Claude Code tried to send 1.2 MB to files.drop.example. Waiting for you.", "Stopped:
    ///   … You kept it stopped.", "Stopped: Codex tried to reach an address Sight doesn't recognize (203.0.113.42).
    ///   It's outside its scope." Another account's connection says whose it is, and its address: "sync-helper, in
    ///   another account on this Mac, sent 12 KB to 192.0.2.17 and received 48 KB."
    /// - 4×: the row's phrase beside the actor's name, with no lead (B4): "Talking to Anthropic", "Received data from
    ///   GitHub", "Downloaded 38 MB · 41 connections", "A tool it ran (npx) made first contact", "Tried to send 1.2
    ///   MB, kept stopped by you", "Tried to reach an address outside its scope".
    /// - 16×: the summary of B10: "Claude Code, through curl, tried to send 1.2 MB to files.drop.example. Sight held
    ///   the connection and you kept it stopped. Nothing was sent."; other lines as at 1×, with the one tool beside the
    ///   actor.
    ///
    /// Which form applies is `ConnectionForm`'s, and what it never says is its: no amount that is not known and
    /// complete, never "Waiting for you." for a line that has closed, and never a name only the program gave as where
    /// a connection went. Names enter only as `SentenceName`s made now with `context`; sizes and times only through its
    /// formatter. Words that are not yet in the guide are proposals, marked on their keys.
    ///
    /// The verb is the guide's "talking to", so this is for a day whose sources count what a connection carries. A
    /// day's lines come from `ConnectionTimeline.lines(of:at:depth:context:verb:)`, which is told the verb.
    static func connection(
        _ burst: Burst,
        at watermark: Watermark,
        depth: Depth,
        context: SentenceContext
    ) -> Sentence? {
        guard let form = ConnectionForm(burst, at: watermark, formatter: context.formatter) else { return nil }
        return ConnectionWording(burst: burst, context: context, verb: .talking).sentence(form, depth: depth)
    }

    /// The actor of a burst's line in the package's own words, for the 4× row's Actor column (B4), which stands beside
    /// the row's phrase: as the 1× sentence names it, capitalized since it stands alone. "Claude Code", "A program
    /// named You", "macOS", "A program Sight couldn't identify", and for a subject that does not act "A program left
    /// over from Claude Code's session (curl)", with the one tool in brackets where the 1× sentence has it, never the
    /// agent alone. Its names have spans and its readings quote as any sentence's do (the lead's ruling G9 on M2-10).
    /// Two forms differ: where the 1× sentence says "A tool Claude Code ran (npx)", the column gives "Claude Code", and
    /// where it says "sync-helper, in another account on this Mac,", the column gives "sync-helper", since the cell
    /// beside it says whose it is.
    static func connectionActor(_ burst: Burst, context: SentenceContext) -> Sentence {
        Sentence(body: ConnectionWording(burst: burst, context: context, verb: .talking).actorAlone(atStart: true))
    }
}
