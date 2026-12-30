// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightFlows
@testable import SightStore
import Testing

/// The program a session was recognized by: what its row learns of it, and what it is read back as (store.md §15.7).
struct FlowStoreSessionProgramTests {
    typealias Path = FlowFact<ObservedString>
    typealias Signing = FlowFact<SigningIdentity>

    static let path = Path.known(ObservedString(Made.rootPath))
    static let otherPath = Path.known(ObservedString("/opt/other/bin/example-agent"))
    static let signing = Signing.known(Made.rootSigning)
    static let otherSigning = Signing.known(Made.signing("com.example.other"))

    /// A program in the words of a test.
    struct Word: Sendable {
        let path: Path
        let signing: Signing

        init(_ path: Path, _ signing: Signing) {
            self.path = path
            self.signing = signing
        }

        func program(of root: SessionRoot = Made.root()) -> FlowRootProgram {
            FlowRootProgram(session: root, path: path, signing: signing)
        }
    }

    // MARK: - Written and read back

    private static let written = [
        Word(path, signing),
        Word(.known(ObservedString(String(repeating: "/ab\u{1F642}d", count: 1000))), signing),
        Word(.known(ObservedString("/opt/'; DROP TABLE session; --/caf\u{E9}")), signing),
        Word(path, .known(SigningIdentity(
            signingIdentifier: ObservedString(String(repeating: "x", count: 5000)),
            teamIdentifier: nil, isPlatformBinary: true, isAdHoc: false, validity: .notChecked
        ))),
        Word(path, .known(SigningIdentity(
            signingIdentifier: ObservedString("adhoc"),
            teamIdentifier: ObservedString(String(repeating: "T", count: 5000)),
            isPlatformBinary: false, isAdHoc: true, validity: .invalid
        ))),
    ] + [UnknownCode.notCovered, .notReported].flatMap { reason in
        [Word(.unknown(reason), signing), Word(path, .unknown(reason)), Word(.unknown(reason), .unknown(reason))]
    }

    /// A record names the session with it, as the session itself does.
    @Test(arguments: written.indices)
    func `it is read back as it was written`(number: Int) async throws {
        let program = Self.written[number].program()
        let fixture = try await FlowStoreFixture.make()
        let flow = try MadeFlow(1, Made.agent(program: program, process: Made.process(4242)))
        try await fixture.write(flow.opened(fixture.looks, farEndNotKept: true))
        let record = try await fixture.record(flow)
        #expect(record.attribution.rootProgram == program)
        let id = try #require(record.sessionID)
        #expect(try await fixture.store.session(id)?.session.rootProgram == program)

        let told = try await FlowStoreFixture.make()
        try await told.store.write(FlowBatch(sessions: [MadeSession(program: program).session()]))
        let sessions = try await told.store.sessions(during: Made.time(-10) ..< Made.time(10), limit: 10)
        #expect(sessions.sessions.map(\.session.rootProgram) == [program])
        let left = try await told.store.leftOpen().sessions
        #expect(left.map(\.rootProgram) == [program])
    }

    // MARK: - Learned once

    /// What the row has, what another word about the session says, and what the row has then.
    struct Lesson: CustomTestStringConvertible, Sendable {
        let testDescription: String
        let first: Word
        let second: Word
        let then: Word

        init(_ name: String, _ first: Word, _ second: Word, _ then: Word) {
            testDescription = name
            self.first = first
            self.second = second
            self.then = then
        }
    }

    private static let nothing = Word(.unknown(.notReported), .unknown(.notReported))
    private static let whole = Word(path, signing)
    private static let unsigned = Word(path, .unknown(.notReported))
    private static let bySignature = Word(.unknown(.notReported), signing)

    static let lessons = [
        Lesson("a signature that comes after the path", unsigned, whole, whole),
        Lesson("a path that comes after the signature", bySignature, whole, whole),
        Lesson("both, where nothing was known", nothing, whole, whole),
        Lesson("one of them, where nothing was known", nothing, unsigned, unsigned),
        Lesson("one that could not be covered", Word(path, .unknown(.notCovered)), whole, whole),
        Lesson(
            "that no provider covers it, where nobody had said a word",
            unsigned, Word(path, .unknown(.notCovered)), Word(path, .unknown(.notCovered))
        ),
        Lesson(
            "nothing, from one that says less",
            Word(path, .unknown(.notCovered)), unsigned, Word(path, .unknown(.notCovered))
        ),
        Lesson("nothing, where all is known", whole, nothing, whole),
        Lesson("nothing of another copy", whole, Word(otherPath, signing), whole),
        Lesson("nothing of another program", whole, Word(path, otherSigning), whole),
        Lesson("no signature of another path", unsigned, Word(otherPath, signing), unsigned),
        Lesson("no path of another signature", bySignature, Word(path, otherSigning), bySignature),
        // A word that does not say what the row knows may be of either program.
        Lesson("no signature with no path beside it", unsigned, bySignature, unsigned),
        Lesson("no path with no signature beside it", bySignature, unsigned, bySignature),
        Lesson("no path once it was let go of", Word(.unknown(.notKept), signing), whole, Word(
            .unknown(.notKept), signing
        )),
        Lesson(
            "nor what only the path could vouch for",
            Word(.unknown(.notKept), .unknown(.notReported)), whole, Word(.unknown(.notKept), .unknown(.notReported))
        ),
    ]

    /// Who tells it: the feed of the sessions, or a connection.
    enum Teller: CaseIterable {
        case session, connection, revision
    }

    @Test(.serialized, arguments: lessons, Teller.allCases)
    func `what is known once stays, and only the same program's facts are added`(
        lesson: Lesson,
        teller: Teller
    ) async throws {
        let fixture = try await FlowStoreFixture.make()
        try await fixture.store.write(FlowBatch(sessions: [MadeSession(program: lesson.first.program()).session()]))
        let process = try Made.process(4242)
        let attribution = try Made.agent(
            program: lesson.second.program(), process: process, joinFlags: teller == .revision ? .revised : []
        )
        switch teller {
        case .session:
            let word = MadeSession(program: lesson.second.program())
            try await fixture.store.write(FlowBatch(sessions: [word.session()]))
        case .connection:
            try await fixture.write(MadeFlow(1, attribution).opened(fixture.looks, farEndNotKept: true))
        case .revision:
            let flow = try MadeFlow(1, Made.app(process: process, joinFlags: .provisional))
            try await fixture.write(flow.opened(fixture.looks))
            try await fixture.write(flow.revised(attribution, keepsFarEnd: false))
        }
        let stored = try await fixture.store.leftOpen().sessions
        #expect(stored.map(\.rootProgram) == [lesson.then.program()])
    }

    /// Within one batch the second word meets what the first one taught.
    @Test func `a batch that tells it twice teaches it once`() async throws {
        let fixture = try await FlowStoreFixture.make()
        let words = [Self.nothing, Self.unsigned, Self.whole, Word(Self.otherPath, Self.otherSigning)]
        try await fixture.store.write(FlowBatch(changes: words.enumerated().map { number, word in
            try MadeFlow(UInt8(number + 1), Made.agent(program: word.program(), process: Made.process(4242)))
                .opened(fixture.looks, farEndNotKept: true)
        }))
        #expect(try await fixture.store.leftOpen().sessions.map(\.rootProgram) == [Self.whole.program()])
    }

    // MARK: - A row that cannot be read

    /// Nothing is stood in for what cannot be read, nothing is written over it, and no other row is lost for it. What
    /// it says of the session cannot be asked, so where the session connects is not stored either. A code says only
    /// that the program is not known. A flag that is none is damage, and costs the session and its connections.
    @Test(arguments: ["root_validity", "root_ad_hoc"])
    func `a program that cannot be read costs its row alone`(column: String) async throws {
        let fixture = try await FlowStoreFixture.make()
        let other = Made.root(5000)
        try await fixture.store.write(FlowBatch(sessions: [
            MadeSession().session(), MadeSession(root: other, firstSeen: 1).session(),
        ]))
        try await fixture.damage("UPDATE session SET \(column) = 9 WHERE root_pid = 4000")
        let isKept = column == "root_validity"
        let page = try await fixture.store.sessions(during: Made.time(-10) ..< Made.time(10), limit: 10)
        #expect(page.sessions.map(\.session.rootProgram) == [Made.program(of: other)]
            + (isKept ? [.notKnown(Made.root())] : []))
        #expect(page.unreadable == (isKept ? 0 : 1))

        let flow = try MadeFlow(1, Made.agent(process: Made.process(4242)))
        let beside = try MadeFlow(2, Made.agent(other, process: Made.process(4243)))
        try await fixture.write(flow.opened(fixture.looks), beside.opened(fixture.looks))
        #expect(fixture.store.farEndsLeftOut == 1)
        let changes = try await fixture.store.changes(after: 0, limit: 10)
        #expect(changes.records.map(\.facts.connection) == (isKept ? [flow.id, beside.id] : [beside.id]))
        #expect(changes.records.map(\.facts.isFarEndNotKept) == (isKept ? [true, false] : [false]))
        #expect(changes.unreadable == (isKept ? 0 : 1))
        #expect(try await fixture.rows("""
        SELECT session.root_pid, session.\(column), flow.destination FROM session
        JOIN flow ON flow.session = session.id ORDER BY 1
        """) == [["4000", "9", "1"], ["5000", isKept ? "3" : "0", "2"]])
    }
}
