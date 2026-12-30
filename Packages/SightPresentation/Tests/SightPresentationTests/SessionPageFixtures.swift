// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightDemo
import SightExplain
import SightNet
@testable import SightPresentation
@testable import SightUI
import Testing

/// The sample day's sessions as the page of one is made from them, and what a page says as lines of text.
@MainActor
enum SessionPageDay {
    static let now = AgentsDay.now

    /// The sample day's words in the format of the page's samples: a US English Mac, on the sample day's clock.
    static let samplesContext = SentenceContext(
        reserved: ActivityDemoTests.context.reserved,
        suffixes: ActivityDemoTests.suffixes,
        formatter: FixedRendering.formatter
    )

    /// What demo mode gives for a session of the sample day, by its agent's name and its project (`AgentsDay.session`).
    static func reading(
        _ name: String = "Claude Code",
        in project: String? = nil,
        at moment: Date = now,
        seenBy observer: DemoObserver = .everything
    ) throws -> AgentSessionReading {
        let session = try #require(AgentsDay.session(named: name, in: project).subject.session)
        let agents = try DemoAgents(
            scenario: ActivityDemoTests.scenario, activity: ActivityDemoTests.activity(seenBy: observer)
        )
        return try #require(agents.sessionReading(of: session, at: moment))
    }

    static func maker(
        _ reading: AgentSessionReading,
        at moment: Date = now,
        identities: NetworkIdentities = NetworkIdentities(),
        context: SentenceContext? = nil
    ) throws -> AgentSessionPageMaker {
        try #require(AgentSessionPageMaker(
            reading, at: moment, id: AgentRow.Identity(1), identities: identities,
            context: context ?? ActivityDemoTests.context
        ))
    }

    /// The page of a reading, as of the read.
    static func page(_ reading: AgentSessionReading, at moment: Date = now) throws -> AgentSessionPage {
        try maker(reading, at: moment).page()
    }

    // MARK: What a page says

    /// Every word of a page, each part on a line of its own, from the top: what a person reads, not how it looks.
    static func lines(_ page: AgentSessionPage) -> [String] {
        let header = page.header
        var lines = [[header.name, header.project, header.state].compactMap(AgentsDay.drawn).joined(separator: " | ")]
        lines += [page.notReadAgain, page.summary?.spoken, page.notice].compactMap(\.self)
        if let timeline = page.timeline {
            lines += ["Timeline: \(timeline.caption)"] + lanes(timeline)
        }
        if let ledger = page.ledger {
            lines.append("\(SessionText.title(ledger.title)): \(ledger.caption ?? "no caption")")
            lines += ledger.shown(all: false).entries.map { row($0.row, ledger.columns) }
            lines += [ledger.fold?.words].compactMap(\.self) + ledger.notes.map(\.spoken)
        }
        return lines
    }

    /// The lanes' words: the total beside each, then what stands out on it.
    private static func lanes(_ timeline: AgentSessionTimeline) -> [String] {
        let commands = switch timeline.commands {
        case let .seen(_, total): ["Commands: \(total ?? "no total")"]
        case let .notWatched(words): [words]
        }
        let network = switch timeline.network {
        case let .seen(_, _, marks, total): ["Network: \(total ?? "no total")"] + marks.map(\.spoken)
        case let .notWatched(words): [words]
        }
        let files = switch timeline.files {
        case let .seen(reads, total): ["Files: \(total ?? "no total")"] + reads.map(\.words.spoken)
        case let .notWatched(words): [words]
        }
        return commands + network + files
    }

    /// The words of a row its ledger has a column for: its group, its name with what goes with it, its status and its
    /// amount.
    static func row(_ row: AgentSessionRow, _ columns: AgentSessionLedger.Columns) -> String {
        let name = [row.name.spoken, row.detail?.spoken].compactMap(\.self).joined(separator: " / ")
        return [
            columns.category ? row.group.title : nil,
            name,
            columns.status ? row.statusText : nil,
            columns.amount ? row.amount : nil,
        ].compactMap(\.self).joined(separator: " | ")
    }

    /// The slices of a page's Network lane and what they count, or none where it has no lane.
    static func bars(
        _ page: AgentSessionPage
    ) -> (bars: [AgentSessionTimeline.Bar], measure: AgentSessionTimeline.Measure)? {
        guard case let .seen(bars, measure, _, _) = page.timeline?.network else { return nil }
        return (bars, measure)
    }
}

extension AgentSessionReading {
    /// The same reading with some of its parts replaced.
    func with(
        inputs: [BurstGrouper.Input]? = nil,
        countedSince: Observed<Date>? = nil,
        connections: Connections? = nil,
        closed: PastClosed? = nil,
        session: OngoingSession? = nil,
        commands: Commands? = nil,
        files: Files? = nil,
        unkeptPlaces: UnkeptPlaces? = nil
    ) -> AgentSessionReading {
        AgentSessionReading(
            inputs: inputs ?? self.inputs,
            dayStart: dayStart,
            hasUnreadable: hasUnreadable,
            connectionsCountedSince: countedSince ?? connectionsCountedSince,
            connections: connections ?? self.connections,
            closed: closed ?? self.closed,
            session: session ?? self.session,
            commands: commands ?? self.commands,
            files: files ?? self.files,
            unkeptPlaces: unkeptPlaces ?? self.unkeptPlaces
        )
    }

    /// The inputs that are no connection of the session's: every gap and look and the watermark, with the others'
    /// connections.
    var withoutConnections: [BurstGrouper.Input] {
        inputs.filter { input in
            guard case let .connection(record) = input else { return true }
            return record.subject.session != session.subject.session
        }
    }

    /// How many connections the session made, counted from the inputs alone.
    var connectionCount: Int {
        var own: Set<ConnectionID> = []
        for case let .connection(record) in inputs where record.subject.session == session.subject.session {
            own.insert(record.id)
        }
        return own.count
    }

    /// The same session as the first release sees it, with no system extension: connections and processes are looked
    /// for every five seconds, so an address is all there is of a place, nothing says how much was carried or what was
    /// decided, and no file is watched.
    ///
    /// Every connection is there, a short one too, which tells the difference between a day that can know and one that
    /// cannot apart from what looks miss. Demo mode's own (`DemoObserver.sampler`) misses them.
    ///
    /// With `end`, only the day up to then is so, and the day has been told of whole since.
    func sampled(until end: Date? = nil) throws -> AgentSessionReading {
        let looks = try #require(LookedOnly(
            from: dayStart, to: end, interval: ProviderCapabilities.sampling.interval
        ))
        let connections = try inputs.map { input -> BurstGrouper.Input in
            guard case let .connection(record) = input, end.map({ record.firstSeen < $0 }) ?? true
            else { return input }
            return try .connection(record.sampled())
        }
        if let end {
            return with(inputs: [.lookedOnly(looks)] + connections, countedSince: .known(end))
        }
        let sampling = ProviderCapabilities.sampling
        let commands: Commands = switch commands {
        case let .began(began, _): .began(began, coverage: .sampled)
        case .notWatched: .notWatched
        }
        return with(
            inputs: [.lookedOnly(looks)] + connections,
            countedSince: .unknown(.notCovered),
            connections: .seen(sampling.coverage, areDecided: sampling.canEnforce),
            commands: commands,
            files: .notWatched
        )
    }
}

private extension ConnectionActivity {
    /// The same connection as the sampling provider sees it. One with no far end known has none to look at.
    func sampled() throws -> ConnectionActivity {
        guard case let .known(endpoint) = remote else { return self }
        let sampling = ProviderCapabilities.sampling
        // A port of this Mac needs no name to be told.
        let seen: Destination = switch destination.naming {
        case .thisMac:
            destination
        default:
            Destination(
                naming: .address(endpoint.address, nameUnknown: .notCovered), claim: nil, category: nil,
                ownerKnown: false
            )
        }
        return try ConnectionActivity(
            id: id, subject: subject, tool: tool, destination: seen, remote: remote,
            direction: direction, bytes: .unknown(.notCovered), firstSeen: firstSeen, firstSeenIsStart: false,
            lastSeen: lastSeen, end: end.map { ConnectionEnd(time: $0.time, isExact: false) },
            firstContact: FirstContact(forActor: .unknown(.notCovered), forMac: .unknown(.notCovered)),
            verdict: nil, reason: nil, hold: nil, coverage: sampling.coverage, interval: sampling.interval
        )
    }
}
