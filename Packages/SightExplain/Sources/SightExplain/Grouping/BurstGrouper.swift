// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightNet

/// Turns the stream of observed connections into bursts: one line's worth of activity by one subject toward one
/// destination, in one class of line (M2-10, plan part 2, with the lead's ruling L4).
///
/// **What joins a burst.** Connections share a burst when they share its key: the subject (its session if it has one,
/// with its actor), the destination (a service's key; else the bytes of a host tied to the address; else the address
/// with the reason it has no name; or this Mac's port) and the class of line (flowing; held, one line for each hold;
/// stopped, for each reason). No display name and no claimed name is part of a key. A new connection joins the open
/// burst of its key when it was first seen less than M after the burst's first sighting and, unless a connection in the
/// burst is still open, no more than Q after its last activity. Otherwise that burst is sealed, and the connection
/// opens a new one. A connection stays in its burst for good, except that an open connection whose line becomes
/// stricter (it is held, or stopped, or comes into a new hold) moves to the burst of that line.
///
/// **What seals a burst** (it then takes no more connections):
/// - quiet: nothing in it open, and the connection stream read Q past its last activity;
/// - span: the connection stream read M past its first sighting;
/// - a gap in the connection stream: every open burst is sealed at the gap's start, and a connection first seen at or
///   before the start of a gap that has already been read never joins a burst, but opens one sealed at once, so that
///   no burst holds connections first seen on both sides of a gap, and none is called quiet across one;
/// - a limit: opening one burst past `Configuration.openBurstsPerSubjectAndClass` for its subject and class, or past
///   `Configuration.openBursts` in all, first seals the oldest open burst (earliest first sighting, then the first
///   opened) of that subject and class, or of all. The oldest keeps its line and only stops taking connections:
///   nothing is dropped and nothing is merged, so a held or stopped line and a first contact always keep a line.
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
/// once, without moving time back. A late connection never joins a sealed burst, across a gap or past Q or M from its
/// first sighting, and is never dropped; it groups as it would have in order while the burst it would join is open.
///
/// **Bounds.** At most `Configuration.openBursts` bursts are open. A sealed burst is kept only while a connection in
/// it is open, and at most `openConnectionLimit` connections are followed; a connection past that is counted in its
/// burst as `Burst.untracked`. Each burst names at most `Configuration.tools` tools and `Configuration.hosts` hosts and
/// counts the rest. Each input costs a constant amount of work and a logarithm of the open bursts for sealing; opening
/// a burst also looks through the subject's open bursts of its class, at most
/// `Configuration.openBurstsPerSubjectAndClass`.
public struct BurstGrouper: Sendable {
    /// The most open connections the grouper follows: what the stream contract lets one stream hold open (§16.2).
    public static let openConnectionLimit = ProviderStream.openRecordLimit

    /// The numbers grouping turns on.
    public let configuration: Configuration

    var open: [BurstKey: BurstID] = [:]
    var states = BurstTable()
    /// The open bursts of each subject and class, each with its first sighting, to find the oldest without a lookup.
    var groups: [BurstKey.Group: [DeadlineQueue.Entry]] = [:]
    var index: [ConnectionID: OpenConnection] = [:]
    var spanQueue = DeadlineQueue()
    var quietQueue = DeadlineQueue()
    var frontier: Date?
    var latestGap: ObservationGap?
    var nextSerial: UInt64 = 1
    var closed: [Burst] = []

    /// Makes a grouper with nothing in it.
    public init(configuration: Configuration = .standard) {
        self.configuration = configuration
    }

    /// Applies inputs, and gives back the bursts that closed, in the order they opened.
    @discardableResult
    public mutating func apply(_ inputs: some Sequence<Input>) -> [Burst] {
        let inputs = Array(inputs)
        let order = inputs.indices.compactMap { Arrival(inputs[$0], at: $0) }.sorted { $0.comesBefore($1) }
        for arrival in order {
            let input = inputs[arrival.offset]
            let point = if case let .connection(record) = input, index.index(forKey: record.id) == nil {
                record.firstSeen
            } else {
                arrival.moment
            }
            if frontier.map({ point > $0 }) ?? true {
                sweep(until: point, inclusive: false)
                frontier = point
            }
            switch input {
            case let .connection(record):
                receive(record)
            case let .gap(gap):
                // Only a gap of the connection stream has a moment (`Input.moment`), so only one comes here.
                startGap(gap.gap)
            case .watermark:
                sweep(until: arrival.moment, inclusive: true)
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
