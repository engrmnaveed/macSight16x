// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What the activity timeline says of the day beside its lines (F2), by the rules the Network section's first sentence
/// and its notes go by (`LedgerSummary`, `LedgerNotes`), so that the two never say more than one another of what was
/// seen (hard rule 12):
///
/// - "Nothing yet." and "That's everything so far today." are said only when the system told of every connection, no
///   time of the day was missed, the connections were read up to now and all that is stored of them could be read.
/// - A day that began when the person erased the activity says since when it speaks.
/// - What no line can say of itself is said once: that Sight only looks, and that it has no names for the addresses.
///
/// A gap is a line of the timeline itself, so none is said here again. One has no such line and is said here: a time in
/// which only the watch on short-lived programs between two looks was at its limit. The looks went on, so it parts no
/// line, and what may be missing is said once over them (`StreamGap.looksWentOn`). Where that is a count, it is
/// Network's: of every time of the day in which something may have been missed.
public struct TimelineSummary: Sendable, Hashable {
    /// Whether the lines are everything there was today, which "That's everything so far today." says.
    public let isWhole: Bool

    /// What stands where there is no line, or `nil` where "Nothing yet." is true: "Sight has seen nothing go online
    /// today."
    public let nothing: Sentence?

    /// What the page says once, a line each, in the order Network has them: that the activity was erased, the times in
    /// which only the watch between two looks was at its limit, through when the connections were read if that is not
    /// up to now, that Sight looks at intervals, that some could not be read, and that the addresses have no names.
    /// What the sources of the day cannot see, its looks and its names, is said at 1× alone.
    public let notes: [Sentence]

    /// What a day says beside its lines.
    ///
    /// - Parameters:
    ///   - day: The whole day's ledger. Its places are not read, so it may be one that was told of the gaps, the looks
    ///     and how far the connections were read, and of no connection.
    ///   - coverage: What the sources of the day's connections cover, which such a ledger does not say, and its looks.
    ///   - bursts: The day's bursts, which may be of an address with no name.
    ///   - depth: The depth the lines are worded at.
    ///   - source: How the source of the connections learns now that one was made, or `nil` when there is no source.
    ///   - beganAtErase: Whether the day began when the person erased the activity, and not at midnight.
    ///   - context: What the words are made with.
    public init(
        _ day: LedgerDay,
        coverage: TimelineCoverage,
        bursts: [Burst],
        depth: Depth,
        source: Coverage?,
        beganAtErase: Bool,
        context: SentenceContext
    ) {
        let erased = beganAtErase ? context.formatter.clockTime(day.start) : nil
        let sawAll = source == .exact && coverage.sawEach && !day.coverage.mayHaveMissed
        isWhole = sawAll && erased == nil

        let words = erased.map { (sawAll ? LedgerSummaryKey.nothingSince : .nothingSeenSince).text($0) }
            ?? (sawAll ? nil : LedgerSummaryKey.nothingSeen.text())
        nothing = words.map { Sentence(body: $0) }

        let isGlance = depth == .glance
        let limits: [String?] = LedgerNotes.watchLimits(
            day, isSampled: coverage.isOfLooksAlone(source: source), context.formatter
        )
        let notes = [erased.map { LedgerSummaryKey.erased.text($0) }] + limits + [
            Sentence.connectionsBehind(day, context: context)?.body,
            isGlance ? coverage.looking(source: source, context: context)?.body : nil,
            day.coverage.hasUnreadable ? LedgerSummaryKey.someUnreadable.text() : nil,
            isGlance ? coverage.noNames(for: bursts) : nil,
        ]
        self.notes = notes.compactMap { $0.map { Sentence(body: $0) } }
    }
}
