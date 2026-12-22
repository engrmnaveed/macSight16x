// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightFlows
import SightNet
@testable import SightStore
import Testing

/// Observed text through the store's own writes and reads: bound as it is, given back byte for byte (hard rule 4).
struct FlowStoreTextTests {
    /// The schema's hostile strings, and text with a zero byte inside, which a C string would cut.
    private static let texts = FlowsSchemaTextTests.hostile + ["before\u{0}after", "\u{0}"]

    private func bytes(_ text: ObservedString?) -> [UInt8]? {
        text.map { Array($0.untrusted.utf8) }
    }

    @Test func `hostile text in every place a connection carries it comes back as it was`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let tables = try await fixture.rows("SELECT name FROM sqlite_schema")
        for (number, text) in Self.texts.enumerated() {
            for isCut in [false, true] {
                let observed = try #require(ObservedString.stored(text, truncated: isCut))
                let process = try FlowProcess(
                    key: Made.processKey(Int32(number * 2 + (isCut ? 1 : 0))),
                    path: .known(observed),
                    name: .known(observed),
                    signing: .known(SigningIdentity(
                        signingIdentifier: observed,
                        teamIdentifier: observed,
                        isPlatformBinary: true,
                        isAdHoc: true,
                        validity: .notChecked
                    )),
                    parent: .unknown(.notReported),
                    account: .known(.another)
                )
                let program = try Made.attribution(of: .program(path: observed), process: process)
                var flow = try MadeFlow.exact(UInt8(number * 2 + (isCut ? 1 : 0)), program)
                flow.hostName = .known(ObservedHostName(name: observed, source: .tlsClientHello))
                try await fixture.write(flow.opened(fixture.exact))

                let record = try await fixture.record(flow)
                let read = try #require(record.attribution.process)
                #expect(try record.facts == flow.facts())
                #expect(record.attribution == flow.attribution)
                for field in [
                    read.path.value, read.name.value, read.signing.value?.signingIdentifier,
                    read.signing.value?.teamIdentifier, record.facts.hostName.value?.name,
                ] {
                    #expect(bytes(field) == bytes(observed))
                    #expect(field?.isTruncated == observed.isTruncated)
                }
                #expect(record.attribution.actor.key.payload == bytes(observed))
            }
        }
        #expect(try await fixture.rows("SELECT name FROM sqlite_schema") == tables)
    }

    @Test func `hostile text in a session comes back as it was`() async throws {
        let fixture = try await FlowStoreFixture.make()
        for (number, text) in Self.texts.enumerated() {
            let observed = ObservedString(text)
            let path = try #require(ObservedString.stored(text, truncated: true))
            let session = try MadeSession(
                root: Made.root(Int32(number), agent: text),
                registryName: observed,
                project: .known(FlowProject(id: nil, path: path)),
                hostName: observed.isTruncated ? .absent : .known(observed),
                firstSeen: Double(number)
            ).session()
            try await fixture.store.write(FlowBatch(sessions: [session]))
            let span = Made.time(Double(number)) ..< Made.time(Double(number) + 1)
            let page = try await fixture.store.sessions(during: span, limit: 1)
            let read = try #require(page.sessions.first?.session)
            #expect(read == session)
            #expect(bytes(read.hostName.value) == (observed.isTruncated ? nil : bytes(observed)))
            #expect(bytes(read.project.value?.path) == bytes(path))
            #expect(read.root.agent.rawValue.utf8.elementsEqual(text.utf8))
        }
    }

    /// Swift calls the two equal; the store compares bytes, as the actor's key does.
    @Test func `two spellings of one path are two actors`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let process = try Made.process(4242)
        for (number, path) in ["/Applications/\u{E9}.app", "/Applications/e\u{301}.app"].enumerated() {
            try await fixture.write(MadeFlow(UInt8(number + 1), Made.app(path, process: process)).opened(fixture.looks))
        }
        #expect(try await Set(fixture.records().map(\.actorID)).count == 2)
    }

    /// The store keeps a time as Unix seconds, and a `Date` counts from 2001: the last bits may differ, once.
    @Test func `a time comes back within a microsecond, and is then stable`() async throws {
        let fixture = try await FlowStoreFixture.make()
        var flow = try MadeFlow()
        for number in 1 ... 50 {
            flow.number = UInt8(number)
            flow.firstSeen = Double(number) * 0.123_456_789
            flow.lastSeen = flow.firstSeen + 0.000_001_7
            try await fixture.write(flow.opened(fixture.looks))
            let read = try await fixture.record(flow).facts.firstSeen
            #expect(abs(read.timeIntervalSince(Made.time(flow.firstSeen))) < 0.000_001)
            #expect(Date(timeIntervalSince1970: read.stored) == read)
        }
    }
}
