// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightDemo
@testable import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

/// The mark beside an actor's name, wherever a feed gives one (views.md §12.7). The accent says "agent or bot" and the
/// gear says "macOS", so a program whose own name says no more than that it is a program has neither, on any page.
@Suite(.timeLimit(.minutes(10)))
@MainActor
struct ActorMarkTests {
    struct Case: Sendable, CustomTestStringConvertible {
        let name: String
        let kind: Subject.Kind
        var isRunning: Observed<Bool>?
        var strength = AttributionStrength.observed
        let mark: ActivityLine.Actor

        var testDescription: String {
            "\(name), \(kind), \(strength)"
        }

        /// An agent and a bot are in a session, and macOS has no name of its own.
        func subject() throws -> Subject {
            try Subject(
                id: ActorID(), session: isRunning.map { _ in SessionID() }, kind: kind,
                name: kind == .system ? .unnamed : .observed(ObservedString("helper")),
                basis: Subject.Basis(strength: strength, rule: nil, sessionRootRunning: isRunning)
            )
        }
    }

    nonisolated static let cases = [
        Case(name: "helper", kind: .agent, isRunning: .known(true), mark: .agent),
        Case(name: "helper", kind: .bot, isRunning: .known(true), mark: .bot),
        Case(name: "A program left over from helper's session", kind: .agent, isRunning: .known(false), mark: .other),
        Case(name: "A program left over from helper's session", kind: .bot, isRunning: .known(false), mark: .other),
        Case(name: "A program from helper's session", kind: .agent, isRunning: .unknown(.notCovered), mark: .other),
        Case(name: "macOS", kind: .system, mark: .system),
        // The strength the resolver gives it on a day of 1.0, where no process is seen to answer for itself.
        Case(name: "Software that looks like part of macOS", kind: .system, strength: .incomplete, mark: .other),
        Case(name: "Software that looks like part of macOS", kind: .system, strength: .remembered, mark: .other),
    ]

    @Test(arguments: cases)
    func `a connection's mark in Activity says no more than the name beside it`(_ given: Case) async throws {
        let subject = try given.subject()
        let row = try await ActivityTableNameTests.row(subject).row
        #expect(row.who.spoken == given.name && row.actor == given.mark)
        #expect(row.detail.sentence.actor == given.mark)
        let record = try ActivityTableFeedTests.remade(ActivityTableNameTests.record(), subject: subject)
        let now = ActivityDemoTests.scenario.now
        let inputs: [BurstGrouper.Input] = [.connection(record), .watermark(DemoActivity.watermark(at: now))]
        let feed = ActivityFeed(
            source: ActivitySource { _ in inputs }, context: ActivityDemoTests.context, now: { now }
        )
        let line = try #require(await ActivityTableFeedTests.read(feed, depth: .glance)?.lines.first)
        #expect(line.spoken.hasPrefix(given.name) && line.actor == given.mark)
    }

    @Test(arguments: cases)
    func `a program's mark in Network says no more than the name beside it`(_ given: Case) async throws {
        let connection = try NetworkProgramsTests.connection(by: given.subject())
        var ledger = DestinationLedger(start: NetworkDay.midnight)
        ledger.apply([connection])
        let entry = try #require(ledger.day(at: NetworkDay.now).entries.first)
        let place = DestinationRow(entry, context: ActivityDemoTests.context)
        let users = NetworkRow(place, id: NetworkRow.Identity("1")).users
        #expect(users.spoken == given.name && users.actors == [given.mark])
        let programs = try await NetworkDay.programs(.list(NetworkProgramsTests.list([connection])))
        #expect(programs.rows.map(\.name.spoken) == [given.name] && programs.rows.map(\.actor) == [given.mark])
    }

    /// What a program read is its own doing. The start of a session is its agent's, whatever runs of it now, and its
    /// row names the agent.
    @Test func `an event's mark is of the actor its row names`() throws {
        let context = ActivityDemoTests.context
        for given in Self.cases where given.kind == .agent {
            let subject = try given.subject()
            let read = SensitiveRead(subject: subject, thing: .awsCredentials, time: NetworkDay.at(9, 39))
            let start = try SessionStart(subject: subject, project: .unknown(.notReported), start: NetworkDay.at(9, 12))
            let id = ActivityLine.Identity(1)
            let ofRead = ActivityTableRow(EventRow(read, context: context), id: id, time: read.time)
            #expect(ofRead.who.spoken == given.name && ofRead.actor == given.mark)
            for verb in ConnectionVerb.allCases {
                let ofStart = ActivityTableRow(EventRow(start, verb: verb, context: context), id: id, time: start.start)
                #expect(ofStart.who.spoken == "helper" && ofStart.actor == .agent)
            }
        }
    }

    /// No source of the feeds reads a subject's kind for a mark. A row of the Agents list is a run of an agent or a
    /// bot, so its file may ask which of the two it is.
    @Test func `no source of the feeds reads a subject's kind past the one rule`() throws {
        let files = try #require(
            FileManager.default.enumerator(at: ActivitySourceScanTests.sources, includingPropertiesForKeys: nil)
        )
        var readers: [String] = []
        for case let file as URL in files where file.pathExtension == "swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            if text.contains("subject.kind") || text.contains("subject?.kind") {
                readers.append(file.lastPathComponent)
            }
        }
        #expect(readers == ["AgentRow+Run.swift"])
    }
}
