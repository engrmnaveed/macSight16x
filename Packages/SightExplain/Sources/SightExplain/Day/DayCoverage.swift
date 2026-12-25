// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightFlows
import SightNet

/// What the sources of a day can know of its connections, given with the day, and before the first read of it too.
///
/// "Not known of this connection" and "no source of this day can know it" are two answers. A connection gives the first
/// by itself (`Observed`). The second is the day's: where none can, a page has no column for the fact, and it goes by
/// this and never by what its rows happen to hold. A day looked at until noon and told of exactly since then can know.
public struct DayCoverage: Sendable, Hashable {
    /// How the sources learn each fact, the best any of them does, or `nil` for no source.
    public let best: ConnectionCoverage?

    /// How the sources learn each fact, the least any of them does, or `nil` for no source.
    public let weakest: ConnectionCoverage?

    /// Whether a source decides on connections, so that each has a status.
    public let decides: Bool

    /// Whether the sources see the connections of the person's own processes and of no others.
    public let isOwnProcessesOnly: Bool

    /// What the sources of this build can know, before anything of the day was read.
    public init(_ sources: some Sequence<ProviderCapabilities>) {
        self.init(sources, runs: [])
    }

    /// What the sources of a day can know: those of this build, and those whose runs the day has.
    init(_ sources: some Sequence<ProviderCapabilities>, runs: some Sequence<FlowRun>) {
        let tables = sources.map(\.coverage) + runs.map(\.coverage)
        let scopes = sources.map(\.scope) + runs.map(\.scope)
        best = tables.joined { $0.rank <= $1.rank ? $0 : $1 }
        weakest = tables.joined { $0.rank >= $1.rank ? $0 : $1 }
        decides = sources.contains(where: \.canEnforce) || runs.contains(where: \.canEnforce)
        isOwnProcessesOnly = !scopes.isEmpty && scopes.allSatisfy { $0 == .sameUser }
    }

    /// Whether a source can know the name of a host, or `nil` for no source. Where none can, the day is one of
    /// addresses, and its places are listed by program (`LedgerCoverage.hasNoNames`).
    public var canKnowNames: Bool? {
        best.map { $0.hostName != .unavailable }
    }

    /// Whether a source can know a fact at all, of any of the day's connections.
    public func canKnow(_ fact: ConnectionFact) -> Bool {
        best.map { $0[fact] != .unavailable } ?? false
    }
}

private extension [ConnectionCoverage] {
    /// One table for all, by which of two is taken for a fact.
    func joined(by choice: (Coverage, Coverage) -> Coverage) -> ConnectionCoverage? {
        first.map { first in
            dropFirst().reduce(first) { all, next in
                ConnectionCoverage(
                    existence: choice(all.existence, next.existence),
                    process: choice(all.process, next.process),
                    remoteAddress: choice(all.remoteAddress, next.remoteAddress),
                    hostName: choice(all.hostName, next.hostName),
                    bytes: choice(all.bytes, next.bytes),
                    startAndEnd: choice(all.startAndEnd, next.startAndEnd),
                    direction: choice(all.direction, next.direction)
                )
            }
        }
    }
}

private extension Coverage {
    /// Its place among the four, the one that knows most first.
    var rank: Int {
        switch self {
        case .exact: 0
        case .sampled: 1
        case .inferred: 2
        case .unavailable: 3
        }
    }
}
