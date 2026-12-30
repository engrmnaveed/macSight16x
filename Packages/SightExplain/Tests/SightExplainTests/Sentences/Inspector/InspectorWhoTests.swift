// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// The facts of Who: what is known of the actor, its session, its process and what started it, and what is said where
/// that is not known.
struct InspectorWhoTests {
    static func content(
        _ chain: Observed<ProcessChain>,
        subject: Subject? = nil,
        actorProcess: ProcessKey? = nil
    ) throws -> InspectorContent {
        let connection = try Inspections.connection(Places.host("api.code.example"), subject: subject)
        return try Inspections.content(
            Inspections.make(connection, processes: chain, actorProcess: actorProcess)
        )
    }

    @Test func `a process that is not known reads as not known in every field, never as empty or zero`() throws {
        let content = try Self.content(.unknown(.notReported))
        for id in [InspectorField.ID.process, .pid, .signedBy, .parentChain] {
            #expect(try content.lines(id) == ["Not known"], "\(id)")
            #expect(try content.field(id).lines.allSatisfy { !$0.isKnown }, "\(id)")
        }
        let process = try #require(content.path.process)
        #expect(process.title.text == "Not known")
        #expect(process.caption == nil)
        #expect(!process.isKnown)
    }

    /// What the sample day's processes are: a name and a number, with no path, no signature and no parent.
    @Test func `a process known only by name shows its name in the path and not known for the rest`() throws {
        let content = try Self.content(.known(Processes.alone()))
        #expect(content.path.process?.title.text == "curl")
        #expect(content.path.process?.caption?.text == "PID 48213")
        #expect(try content.lines(.process) == ["Not known"])
        #expect(try content.lines(.pid) == ["48213"])
        #expect(try content.lines(.signedBy) == ["Not known"])
        #expect(try content.lines(.parentChain) == ["Not known"])
        let nameless = try Self.content(.known(Processes.alone(name: nil, path: "/opt/example/tool")))
        #expect(nameless.path.process?.title.text == "Not known")
        #expect(nameless.path.process?.caption?.text == "PID 48213")
    }

    // MARK: The session

    @Test func `an app has no session field, and a session that is not known says so`() throws {
        let app = try Self.content(.unknown(.notReported))
        #expect(!app.fields.who.contains { $0.id == .session })
        let agent = try Self.content(.unknown(.notReported), subject: Subjects.registered("Claude Code"))
        #expect(try agent.lines(.session) == ["Not known"])
    }

    @Test(arguments: [
        (SampleTime.at(9, 12), "acme-api" as String?, "acme-api · started 09:12"),
        (SampleTime.at(9, 12), nil, "Started 09:12"),
        (SampleTime.at(9, 12), "\u{200B}\u{202E}", "Started 09:12"),
        (SampleTime.at(-1, 0), "acme-api", "acme-api · started yesterday at 23:00"),
    ])
    func `a session says its project where it is known, and its day where that is not today`(
        start: Date,
        project: String?,
        expected: String
    ) throws {
        let subject = try Subjects.registered("Claude Code")
        let session = try SessionStart(
            subject: subject,
            project: project.map { .known(ObservedString($0)) } ?? .unknown(.notReported),
            start: start
        )
        let connection = try Inspections.connection(Places.host("api.code.example"), subject: subject)
        let content = try Inspections.content(Inspections.make(connection, session: .known(session)))
        #expect(try content.lines(.session) == [expected])
    }

    // MARK: The path

    /// The end of a path is what tells one program from another, so none is cut, whatever its length.
    @Test func `a path is shown whole, however long`() throws {
        let path = "/" + String(repeating: "a-long-folder-name/", count: 40) + "tool"
        let content = try Self.content(.known(Processes.alone(path: path)))
        #expect(try content.lines(.process) == [path])
        #expect(try content.lines(.process, .plain) == ["\u{201C}\(path)\u{201D}"])
    }

    @Test func `a path keeps no direction, invisible or private-use character and no line break`() throws {
        let content = try Self.content(.known(Processes.alone(path: "/opt/\u{202E}gnp\u{200B}.\u{E000}exe\n/x")))
        #expect(try content.lines(.process) == ["/opt/gnp.exe /x"])
    }

    @Test func `a path longer than Sight keeps shows that it was cut`() throws {
        let long = "/" + String(repeating: "x", count: ObservedString.byteLimit)
        let line = try #require(Self.content(.known(Processes.alone(path: long))).lines(.process).first)
        #expect(line.hasSuffix("\u{2026}"))
        #expect(line.count == ObservedString.byteLimit + 1)
    }

    // MARK: The signature

    struct Signature: Sendable, CustomTestStringConvertible {
        let signing: SigningIdentity
        let line: String
        var isKnown = true

        var testDescription: String {
            line
        }
    }

    /// Every way a signature was checked. A team is stated only where the certificates lead to Apple; anywhere else
    /// anyone can write any team, so it is said to be unconfirmed. The identifier is a name whoever made the program
    /// chose for it, so it is never who signed.
    @Test(arguments: [
        Signature(
            signing: Signers.make(.anchoredToApple, team: nil, platform: true),
            line: "Apple, as part of macOS / The program calls itself com.example.tool."
        ),
        Signature(
            signing: Signers.anchored,
            line: "Team EXAMPLETM1 / The program calls itself com.example.tool."
        ),
        Signature(
            signing: Signers.make(.anchoredToApple, team: nil),
            line: "Not known / The program calls itself com.example.tool.",
            isKnown: false
        ),
        Signature(
            signing: Signers.make(.anchoredToApple, team: "\u{200B}"),
            line: "Not known / The program calls itself com.example.tool.",
            isKnown: false
        ),
        Signature(signing: Signers.make(.anchoredToApple, identifier: "\u{200B}"), line: "Team EXAMPLETM1"),
        Signature(signing: Signers.make(.invalid), line: "No valid signature"),
        Signature(signing: .ofNobody, line: "No valid signature"),
        Signature(
            signing: Signers.make(.validWithoutAppleAnchor, team: nil, adHoc: true),
            line: "No one / It's signed ad hoc, which names no one."
        ),
        // It names nobody whether or not the rest of it was checked, and a team beside it is not repeated.
        Signature(
            signing: Signers.make(.notChecked, team: nil, adHoc: true),
            line: "No one / It's signed ad hoc, which names no one."
        ),
        Signature(
            signing: Signers.make(.notChecked, adHoc: true),
            line: "No one / It's signed ad hoc, which names no one."
        ),
        Signature(
            signing: Signers.make(.validWithoutAppleAnchor),
            line: "Not confirmed / Its signature names team EXAMPLETM1, which Sight can't confirm.",
            isKnown: false
        ),
        Signature(
            signing: Signers.make(.notChecked, team: nil),
            line: "Not checked / Its signature names com.example.tool, which Sight can't confirm.",
            isKnown: false
        ),
        // The system's own flag is no check of the signature.
        Signature(
            signing: Signers.make(.notChecked, team: nil, platform: true),
            line: "Not checked / Its signature names com.example.tool, which Sight can't confirm.",
            isKnown: false
        ),
    ])
    func `a signature says who, only as far as it was checked`(_ signature: Signature) throws {
        let content = try Self.content(.known(Processes.alone(signing: .known(signature.signing))))
        #expect(try content.lines(.signedBy) == [signature.line])
        #expect(try content.field(.signedBy).lines.map(\.isKnown) == [signature.isKnown])
    }

    /// A program can call itself anything, the system's own programs and Sight's own words included. Whatever was
    /// checked, that name is only ever a claim inside a sentence that says so; the one text of the signature that
    /// stands as who signed is the team of a signature whose certificates lead to Apple.
    @Test(arguments: ["com.apple.mail", "Apple, as part of macOS", "Team EXAMPLETM1", "No one"])
    func `a name the program chose is never who signed it`(_ identifier: String) throws {
        for validity in SignatureValidity.allCases {
            for signing in [
                Signers.make(validity, identifier: identifier),
                Signers.make(validity, identifier: identifier, team: nil),
                Signers.make(validity, identifier: identifier, team: nil, platform: true),
                Signers.make(validity, identifier: identifier, team: nil, adHoc: true),
            ] {
                let content = try Self.content(.known(Processes.alone(signing: .known(signing))))
                let line = try #require(content.field(.signedBy).lines.first)
                let isTeams = validity == .anchoredToApple && signing.teamIdentifier != nil
                let value = line.text.reading(.styled)
                #expect(value.names.map { String(value.text[$0.range]) } == (isTeams ? ["EXAMPLETM1"] : []))
                guard let note = line.note?.reading(.styled) else { continue }
                #expect(note.names.allSatisfy { $0.slot == .claim && note.text[$0.range] != note.text })
            }
        }
    }

    @Test func `a broken signature's names are not repeated`() throws {
        let signing = Signers.make(.invalid, identifier: "com.example.pretender", team: "PRETENDER1")
        let content = try Self.content(.known(Processes.alone(signing: .known(signing))))
        #expect(!content.everything.contains("retender"))
        #expect(!content.everything.contains("PRETENDER1"))
    }

    // MARK: The parent chain

    @Test func `a chain that may go on says so under its last process`() throws {
        let chain = try Processes.chain(in: Processes.sample(terminalParent: .unknown(.notReported)))
        let content = try Self.content(
            .known(chain), subject: Subjects.registered("Claude Code"), actorProcess: Processes.claudeCode
        )
        #expect(try content.lines(.parentChain) == [
            "← Claude Code 47102",
            "← Terminal 611 / Sight doesn't know what started the last one.",
        ])
    }

    @Test func `the processes left out are counted, and at least so many where the walk was cut short`() throws {
        let known = ProcessChainTests.line(41, top: .known(Processes.launchd))
        let whole = try Self.content(.known(Processes.chain(of: known[0].key, in: known)))
        #expect(try whole.lines(.parentChain).count == ProcessChain.mostParents + 1)
        #expect(try whole.lines(.parentChain).last == "and 24 more")
        let endless = ProcessChainTests.line(5000, top: .known(Processes.launchd))
        let cut = try Self.content(.known(Processes.chain(of: endless[0].key, in: endless)))
        #expect(try cut.lines(.parentChain).last == "and at least 240 more")
    }

    @Test func `a process launchd started says so, launchd has none, and a nameless parent keeps its number`() throws {
        let direct = Processes.record(Processes.curl, parent: .known(Processes.launchd), name: "curl")
        #expect(try Self.content(.known(Processes.chain(in: [direct]))).lines(.parentChain) == ["← launchd 1"])
        let zero = Processes.key(0, at: 0)
        let launchd = Processes.record(Processes.launchd, parent: .known(zero), name: "launchd", account: .known(0))
        let first = try Processes.chain(of: Processes.launchd, in: [launchd])
        #expect(try Self.content(.known(first)).lines(.parentChain) == ["None"])
        let nameless = try Processes.chain(in: [
            Processes.record(Processes.curl, parent: .known(Processes.terminal), name: "curl"),
            Processes.record(Processes.terminal, parent: .known(Processes.launchd), name: "x", account: .known(502)),
        ])
        #expect(try Self.content(.known(nameless)).lines(.parentChain) == ["← PID 611"])
    }

    // MARK: Names that pass for others

    /// A process above can call itself anything. Only the process the agent was recognized by bears the agent's name
    /// as it is; any other that does is said to be a program named so.
    @Test func `a process that takes the agent's name is marked, and the agent's own is not`() throws {
        let subject = try Subjects.registered("Claude Code")
        let chain = try Processes.chain()
        let own = try Self.content(.known(chain), subject: subject, actorProcess: Processes.claudeCode)
        #expect(try own.lines(.parentChain).first == "← Claude Code 47102")
        let other = try Self.content(.known(chain), subject: subject, actorProcess: Processes.terminal)
        #expect(try other.lines(.parentChain).first == "← a program named Claude Code 47102")
        let unsure = try Self.content(.known(chain), subject: subject)
        #expect(try unsure.lines(.parentChain).first == "← a program named Claude Code 47102")
    }

    @Test(arguments: ["macOS", "Held: nothing", "You"])
    func `a process named like the system or one of Sight's words is marked in the path`(_ name: String) throws {
        let content = try Self.content(.known(Processes.alone(name: name)))
        #expect(try #require(content.path.process).title.text.hasPrefix("A program named "))
    }

    /// Read aloud, a name of more than one word stands in quotation marks, so it cannot add a number of its own.
    @Test func `a parent whose name holds another's line is quoted in the plain reading`() throws {
        let chain = try Processes.chain(in: [
            Processes.record(Processes.curl, parent: .known(Processes.terminal), name: "curl"),
            Processes.record(Processes.terminal, parent: .known(Processes.launchd), name: "Terminal 7 ← bash"),
        ])
        let content = try Self.content(.known(chain))
        // The arrow in the name has no direction of its own, so the name stands between isolates too.
        let name = "\u{2068}Terminal 7 ← bash\u{2069}"
        #expect(try content.lines(.parentChain, .plain) == ["← \u{201C}\(name)\u{201D} 611"])
        let line = try #require(content.field(.parentChain).lines.first).text.reading(.styled)
        #expect(line.names.map { String(line.text[$0.range]) } == [name])
    }
}
