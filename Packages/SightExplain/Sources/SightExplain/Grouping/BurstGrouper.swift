// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// Turns the stream of observed connections into bursts: one line's worth of activity by one subject toward one
/// destination, in one class of line (M2-10, plan part 2, with the lead's rulings L4 and W1 to W5).
///
/// **A connection is in the burst of its current key, and a burst shows only what its key says.** The key is the
/// subject (its session if it has one, with its actor and whose account it runs as), the destination (a service's key;
/// else the bytes of a host tied to the address; else the address with the reason it has no name; or this Mac's port)
/// and the class of line (flowing; held, one line for each hold; stopped, for each reason). No display name and no
/// claimed name is part of a key. A record that changes any part of an open connection's key moves the connection to
/// the burst of its new key: another actor, session or account, another destination (an address that later gets its
/// name), or a stricter line (it is held, or stopped, or comes into a new hold). A line never gets less strict: a held
/// connection stays in its hold's line when the hold ends, whatever its later records say, and a stopped one stays in
/// the line of the reason it was first stopped for. A burst's subject is its key's actor, session and account, with the
/// weakest basis any record in it gave (`BurstSubject`); its destination is that of the record that opened it, and its
/// line its key's.
///
/// **What joins a burst.** A connection is placed at its first sighting, or, when a record moves it, at the moment of
/// that record. It joins the open burst of its key when it is placed less than M after the burst's first sighting
/// (not asked of a held line) and, unless a connection in the burst is still open, no more than Q after its last
/// activity: exactly Q after still joins. Otherwise that burst is sealed, and the connection opens a new one. A late
/// connection placed before a flowing or stopped burst's first sighting joins only if every connection in the burst
/// would still have been placed less than M after its own sighting; if not, it has a burst of its own, sealed for its
/// span then (the lead's ruling W4). So every connection of a flowing or stopped burst was placed less than M after its
/// first sighting.
///
/// **One hold, one line** (the lead's ruling W2). A connection with hold H joins H's line while that line is not
/// closed, however long it has been open, and across a gap: the policy engine, not timing, says which connections are
/// one hold. A held line is never sealed for its span or by a gap, and never by a limit while a connection in it is
/// open. It is sealed only once nothing in it is open, so it closes when it is sealed. A gap that falls inside it is
/// kept (`Burst.Hold.gapInside`), and its quiet is counted again from the gap's end. **Stated, not handled here:** once
/// a held line has closed, a later connection with the same `HoldID` opens a new line, which the view may join to it by
/// that identifier; and a hold's outcome needs an input the grouper gets with M3. A hold is taken to be one subject's,
/// to one destination, as the policy engine joins connections to a hold (policy-engine §6): connections with one
/// `HoldID` and two keys are two lines.
///
/// **What seals a burst** (it then takes no more connections):
/// - quiet: nothing in it open, and the connection stream read more than Q past its last activity;
/// - span: the connection stream read M past its first sighting, but for a held line;
/// - a gap in the connection stream: every open burst but a held line is sealed at the gap's start, and a connection
///   first seen at or before the start of a gap that has already been read never joins a flowing or stopped burst, but
///   opens one sealed at once, so that no such burst holds connections placed on both sides of a gap, and none is
///   called quiet across one. A gap in the process stream seals nothing: connections were still observed through it,
///   and an attribution made without process coverage is the adapter's to mark in the subject's basis (M2-07), which
///   a burst carries at its weakest;
/// - a limit (the lead's ruling W3): opening one burst at `Configuration.openBurstsPerSubjectAndClass` for its subject
///   and class first seals that subject's oldest candidate of that class; at `Configuration.openBursts` in all, the
///   oldest candidate of the subject with the most open bursts, so that a flood seals the flooder's lines. A candidate
///   is any open burst but a held line with an open connection; the oldest is the one first seen earliest, then the
///   one opened first. If there is none, nothing is sealed. A burst sealed so keeps its line and only stops taking
///   connections: nothing is dropped and nothing is merged. **Stated limit:** a flood spread over very many subjects,
///   each with as many open bursts as another subject, can still seal that subject's flowing line, which then goes on
///   in a second line; nothing is hidden or merged.
///
/// Time is the stream's: the moments inputs report and the watermark's reading of the connection stream, never the
/// clock. Quiet is never assumed: a watermark that has not read the connection stream seals nothing.
///
/// **Closing.** A burst is closed once it is sealed and every connection in it has ended; `apply(_:)` hands it back
/// then, and the grouper keeps nothing of it. Until then it is in `bursts`.
///
/// **Order of arrival.** A call's inputs are applied in the order of the moments they report (a record its last
/// sighting or its end, a gap its start, a watermark its reading of the connection stream), so one moment's inputs may
/// come in any order: connections go first, by identifier, then a gap that starts at that moment, then the watermark.
/// The records of one connection go by their moments, an open record before the one that ends it, and otherwise in the
/// order they came. Time moves on with each input to its moment, except that a connection the grouper has not seen
/// moves it only to its first sighting, so that a connection reported after it was first seen still joins the burst
/// that was open then. `group(_:configuration:)` sorts a whole batch, so it takes any order. Calls that each give whole
/// moments in time order, with the watermark never ahead of a moment still to come (the store's time order, §16.2),
/// give the same bursts as one batch. An input that comes after time has passed its moment is late: it is applied at
/// once, without moving time back, and a late connection is never dropped and never joins a sealed burst. A watermark
/// that reads the connection stream to before a moment already applied changes nothing (the lead's ruling W5). That is
/// the one thing a batch does otherwise: sorted, the watermark comes before the later moment, and may seal a burst
/// there that calls left open, so that a connection first seen before the watermark and reported with that moment
/// joins the burst in calls and opens another in a batch.
///
/// **Bounds.** At most `Configuration.openBursts` bursts are open, or, if a burst opens when every open one is a held
/// line with an open connection, one more than those lines, which are at most `openConnectionLimit`; for one subject
/// and class likewise. A sealed burst is kept only while a connection in it is open, and at most `openConnectionLimit`
/// connections are followed; a connection past that is counted in its burst as `Burst.untracked`. Each burst names at
/// most `Configuration.tools` tools and `Configuration.hosts` hosts and counts the rest. Each input costs a constant
/// amount of work and a logarithm of the open bursts for sealing; opening a burst at the limit for its subject and
/// class also looks through that subject's open bursts of the class. The limit in all finds the subject with the most
/// open bursts at the top of a heap of the subjects' standings (how many bursts each has open, and its oldest
/// candidate), skipping stale entries. A subject's standing is worked out again only when the limit in all is reached
/// after one of its bursts opened, was sealed, was first seen earlier, or became a candidate or stopped being one:
/// once for all those changes, a look through its open bursts (at most `Configuration.openBurstsPerSubjectAndClass`
/// of each class, and its held lines with an open connection besides) and a logarithm of the subjects.
public struct BurstGrouper: Sendable {
    /// The most open connections the grouper follows: what the stream contract lets one stream hold open (§16.2).
    public static let openConnectionLimit = ProviderStream.openRecordLimit

    /// The numbers grouping turns on.
    public let configuration: Configuration

    /// The open burst of each key: where a connection with that key goes, unless the burst refuses it.
    var open: [BurstKey: BurstID] = [:]
    var states = BurstTable()
    /// The open bursts of each subject and class, each with its first sighting, to find the oldest without a lookup.
    var groups: [BurstKey.Group: [DeadlineEntry]] = [:]
    /// Each subject with an open burst, as the limit in all last read it; the subjects in the order it takes them; and
    /// the subjects whose standing may have changed since.
    var standings: [BurstKey.Subject: Standing] = [:]
    var ranking = Heap<Rank>()
    var changed: Set<BurstKey.Subject> = []
    var index: [ConnectionID: OpenConnection] = [:]
    /// The bursts that are not held lines by when their span runs out, and those with nothing open by their quiet.
    var spanQueue = DeadlineQueue()
    var quietQueue = DeadlineQueue()
    /// The time the grouper has moved to: the moment of each input, but a new connection's first sighting.
    var frontier: Date?
    /// The latest moment of any input applied, which a watermark behind it does not move back.
    var reached: Date?
    var latestGap: StreamGap?
    var nextSerial: UInt64 = 1
    var closed: [Burst] = []

    /// Makes a grouper with nothing in it.
    public init(configuration: Configuration = .standard) {
        self.configuration = configuration
    }

    /// Makes a grouper with nothing in it for another book of the day, whose bursts are numbered on from those of the
    /// one before: a page that kept a number of an old burst never finds another burst under it.
    public init(after other: BurstGrouper) {
        configuration = other.configuration
        nextSerial = other.nextSerial
    }

    /// Applies inputs, and gives back the bursts that closed, in the order they opened.
    @discardableResult
    public mutating func apply(_ inputs: some Sequence<Input>) -> [Burst] {
        let inputs = Array(inputs)
        let order = inputs.indices.compactMap { Arrival(inputs[$0], at: $0) }.sorted { $0.comesBefore($1) }
        for arrival in order {
            let input = inputs[arrival.offset]
            if case .watermark = input, let reached, arrival.moment < reached {
                continue
            }
            reached = max(reached ?? arrival.moment, arrival.moment)
            let point = if case let .connection(record) = input, index.index(forKey: record.id) == nil {
                record.firstSeen
            } else {
                arrival.moment
            }
            if frontier.map({ point > $0 }) ?? true {
                sweep(until: point, readThrough: false)
                frontier = point
            }
            switch input {
            case let .connection(record):
                receive(record)
            case let .gap(gap):
                // Only a gap of the connection stream has a moment (`Input.moment`), so only one comes here.
                startGap(gap)
            case .watermark:
                sweep(until: arrival.moment, readThrough: true)
            case .lookedOnly:
                // It has no moment, so none comes here.
                break
            }
        }
        let result = closed.sorted { $0.id < $1.id }
        closed.removeAll()
        return result
    }

    /// The bursts not yet closed, open or sealed with a connection still open, in the order they opened.
    public var bursts: [Burst] {
        states.all.sorted { $0.id < $1.id }.map { $0.burst(talking: talking(of: $0)) }
    }

    /// Groups a batch of inputs in any order, and gives back every burst, closed or not, in the order they opened.
    public static func group(_ inputs: some Sequence<Input>, configuration: Configuration = .standard) -> [Burst] {
        var grouper = BurstGrouper(configuration: configuration)
        let closed = grouper.apply(inputs)
        return (closed + grouper.bursts).sorted { $0.id < $1.id }
    }
}
