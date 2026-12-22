// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightExplain
import SightNet
import Testing

/// B10's own connection, word for word: the one Sight held at 09:40:07 and the person kept stopped, against the frame
/// and the copy guide's "The hold, in full".
///
/// Where the words depart from the frame, on purpose:
/// - the host is the copy guide's `files.drop.example`, where the frame still draws its older name;
/// - Name from reads "Connection": only a name the connection itself carried is tied to its address, so the frame's
///   "DNS answer, TLS server name" would be a claim (the lead's ruling Q11 on M2-13);
/// - Signed by has no certificate's name, which no source gives (Q10);
/// - the chain has no `zsh`, and Claude Code under its own name, as the sample day has them;
/// - First seen reads "New today" and to the second (Q16, Q18), Held for in words, and the verdict's word is "Stopped
///   by you", the status the guide has for it.
struct InspectorFrameTests {
    static func inspection() throws -> ConnectionInspection {
        let connection = try Inspections.keptStopped()
        let signing = Signers.make(.anchoredToApple, identifier: "com.example.curl", team: nil, platform: true)
        return try Inspections.make(
            connection,
            processes: .known(Processes.chain(in: Processes.sample(signing: .known(signing)))),
            actorProcess: Processes.claudeCode,
            session: .known(SessionStart(
                subject: connection.subject,
                project: .known(ObservedString("acme-api")),
                start: SampleTime.at(9, 12)
            )),
            hold: ConnectionInspectionTests.span()
        )
    }

    @Test func `the path runs from the actor to the address, with the verdict on it`() throws {
        let path = try Inspections.content(Self.inspection()).path
        let nodes = path.nodes.map { [$0.title, $0.caption].map { $0?.reading(.styled).text } }
        #expect(nodes == [
            ["Claude Code", "acme-api"],
            ["curl", "PID 48213"],
            ["files.drop.example", "name"],
            ["203.0.113.77:443", "address and port"],
        ])
        #expect(path.nodes.map(\.isKnown) == [true, true, true, true])
        #expect(path.verdict == .stoppedByYou)
        #expect(path.verdict.text == "Stopped by you")
    }

    @Test func `the summary is the frame's sentence`() throws {
        let content = try Inspections.content(Self.inspection())
        let sentence = "Claude Code, through curl, tried to send 1.2 MB to files.drop.example. "
            + "Sight held the connection and you kept it stopped. Nothing was sent."
        #expect(content.summary.text == sentence)
        #expect(content.actorKind == .agent)
        // The frame has the older host name in it.
        let older = sentence.replacingOccurrences(of: "files.drop.example", with: "files.drop-example.net")
        #expect(try Frames.text("B10-Connection-inspector-16x.dc.html").contains(older))
    }

    @Test func `every field reads as the frame has it, but for the departures named above`() throws {
        let content = try Inspections.content(Self.inspection())
        #expect(content.fields.who.map(\.label) == [
            "Actor", "Session", "Process", "PID", "Signed by", "Parent chain",
        ])
        #expect(try content.lines(.actor) == ["Claude Code"])
        #expect(try content.lines(.session) == ["acme-api · started 09:12"])
        #expect(try content.lines(.process) == ["/usr/bin/curl"])
        #expect(try content.lines(.pid) == ["48213"])
        #expect(try content.lines(.signedBy)
            == ["Apple, as part of macOS / The program calls itself com.example.curl."])
        #expect(try content.lines(.parentChain) == ["← Claude Code 47102", "← Terminal 611"])

        #expect(content.fields.place.map(\.label) == [
            "Host", "Name from", "Address and port", "Owner", "Category", "First seen",
        ])
        #expect(try content.lines(.host) == ["files.drop.example"])
        #expect(try content.lines(.nameFrom) == ["Connection"])
        #expect(try content.lines(.addressAndPort) == ["203.0.113.77:443"])
        #expect(try content.lines(.owner) == ["Not known"])
        #expect(try content.lines(.category) == ["Unrecognized"])
        #expect(try content.lines(.firstSeen) == ["New today, 09:40:07 / for this agent and for this Mac"])

        #expect(content.fields.amount.map(\.label) == ["Sent", "Received", "Held for"])
        #expect(try content.lines(.sent) == ["0 bytes of 1.2 MB / The upload never left this Mac."])
        #expect(try content.lines(.received) == ["0 bytes"])
        #expect(try content.lines(.heldFor) == ["24 seconds"])
        #expect(try Frames.draws("0 bytes of 1.2 MB", in: "B10-Connection-inspector-16x.dc.html"))
        #expect(InspectorFields.closing == "Sight shows who was talking and how much, never what was said.")
        #expect(InspectorFields.Section.allCases.map(\.title) == ["Who", "Where", "How much"])
    }

    /// The hold in the copy guide's own words: who it was and where it went, as the guide lists them.
    @Test func `the fields say what the guide's hold in full says`() throws {
        let content = try Inspections.content(Self.inspection())
        let who = try CopyGuide.line(startingWith: "- Who: ")
        let place = try CopyGuide.line(startingWith: "- Where: ")
        for text in try content.lines(.actor) + ["acme-api", "curl"] {
            #expect(who.contains(text), "\(text)")
        }
        #expect(try content.lines(.host).allSatisfy(place.contains))
    }

    /// The frame draws a "?" beside nine of these fields, and names each button.
    @Test func `a field has the frame's question mark, and no other field has one`() throws {
        let content = try Inspections.content(Self.inspection())
        #expect(content.all.compactMap(\.help) == InspectorHelp.allCases)
        let frame = try Frames.text("B10-Connection-inspector-16x.dc.html")
        for help in InspectorHelp.allCases {
            #expect(frame.contains("aria-label=\"\(help.question)\""), "\(help.question)")
            #expect(help.answer.hasSuffix("."))
        }
        let without = content.all.filter { $0.help == nil }.map(\.id)
        #expect(without == [.actor, .session, .category, .sent, .received, .heldFor])
    }

    @Test func `the content prints as placeholders`() throws {
        let content = try Inspections.content(Self.inspection())
        var dumped = ""
        dump(content, to: &dumped)
        for text in ["curl", "acme-api", "files.drop.example", "203.0.113.77"] {
            #expect(!dumped.contains(text), "\(text)")
            #expect(!"\(content)".contains(text), "\(text)")
        }
    }
}
