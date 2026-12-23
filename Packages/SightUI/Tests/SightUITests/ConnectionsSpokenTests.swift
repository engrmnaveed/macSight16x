// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightUI
import Testing

/// What VoiceOver reads for the connections list and the inspector (views.md §15.8), word for word: the views attach
/// these and compose nothing themselves. Whether a view attaches the right one is for the by-ear pass (M1-17).
struct ConnectionsSpokenTests {
    private let formatter = FixedRendering.formatter

    private func row(_ item: ConnectionListItem) -> String {
        ConnectionsSpoken.row(item, now: ConnectionSamples.now, formatter: formatter).label
    }

    private func fact(_ connection: InspectedConnection, _ kind: InspectedFact.Kind) throws -> SpokenElement {
        try ConnectionsSpoken.fact(#require(connection.facts.first { $0.id == kind }, "\(kind)"))
    }

    @Test func `a row reads its time, its far end and its verdict`() {
        let list = ConnectionSamples.list
        #expect(row(list.items[0]) == "9:40:07\u{202F}AM, files.drop.example, Stopped by you")
        #expect(row(list.items[4]) == "9:26:02\u{202F}AM, telemetry.toolchain.example, New")
        let every = ConnectionSamples.everyKind
        #expect(row(every.items[0]) == "10:01:00\u{202F}AM, This Mac, Allowed")
        #expect(row(every.items[1]) == "10:00:00\u{202F}AM, \(ConnectionSamples.longAddress), Seen only")
        #expect(row(every.items[6]) == "2:02:00\u{202F}PM, Yesterday, registry.npmjs.org, In scope")
    }

    /// Where the list is one column a row draws neither, and its one help tag says both.
    @Test func `the narrow row's help tag says the far end and the verdict`() {
        #expect(ConnectionsSpoken.narrowTag(ConnectionSamples.list.items[0]) == "files.drop.example, Stopped by you")
        #expect(ConnectionsSpoken.narrowTag(ConnectionSamples.everyKind.items[0]) == "This Mac, Allowed")
    }

    /// The verdict is read before the address, where the diagram has it, and each node with the line beneath it.
    @Test func `the path reads its nodes in order with the verdict before the address`() {
        let hold = ConnectionsSpoken.path(ConnectionSamples.hold.path)
        #expect(hold.label == "Path")
        #expect(hold.value == "Claude Code, “acme-api”, curl, PID 48213, files.drop.example, name, Stopped by you, "
            + "203.0.113.77:443, address and port")
        let another = ConnectionsSpoken.path(ConnectionSamples.anotherAccount.path)
        #expect(another.value == "Another account on this Mac, Name not shown, name, Seen only, "
            + "[2001:db8:85a3::8a2e:370:7334]:443, address and port")
    }

    @Test func `a fact reads its label, its lines, their notes and its kind`() throws {
        let hold = ConnectionSamples.hold
        #expect(try fact(hold, .actor) == SpokenElement(label: "Actor", value: "Claude Code, Agent"))
        #expect(try fact(hold, .pid) == SpokenElement(label: "PID", value: "48213"))
        #expect(try fact(hold, .parentChain) == SpokenElement(
            label: "Parent chain",
            value: "← “Claude Code” 47102, ← Terminal 611, Sight doesn't know what started the last one."
        ))
        #expect(try fact(hold, .category) == SpokenElement(label: "Category", value: "Unrecognized"))
        #expect(try fact(hold, .sent) == SpokenElement(
            label: "Sent", value: "0 bytes of 1.2 MB, The upload never left this Mac."
        ))
        #expect(try fact(ConnectionSamples.nameHidden, .actor).value == "OpenClaw, Bot")
        let host = try fact(ConnectionSamples.nameHidden, .host)
        #expect(host.value == "Name hidden, " + ConnectionSamples.nameHiddenWhy)
    }

    /// The reading is the plain one, whatever the drawn text is: a hostile name reaches VoiceOver as it was given.
    @Test func `the plain reading is read, for any name`() {
        let hostile = "**x** [a](b) `c` %@ \u{202E}evil"
        let item = ConnectionListItem(
            id: .init(UUID()), time: ConnectionSamples.now,
            remote: ActivityCellText(text: "drawn", names: [], spoken: hostile, style: .dataSmall),
            remoteContent: .host, verdict: .new, verdictText: "New"
        )
        #expect(row(item) == "10:02:00\u{202F}AM, \(hostile), New")
        let line = InspectedFact.Line(
            ActivityCellText(text: "drawn", names: [], spoken: hostile, style: .data), style: .data
        )
        #expect(ConnectionsSpoken.fact(InspectedFact(.host, label: "Host", lines: [line])).value == hostile)
    }

    @Test func `a limited list says how many it holds`() {
        #expect(ConnectionsText.onlyNewest(formatter.count(200)) == "Only the newest 200 are listed.")
        #expect(ConnectionsText.newestFirstWithPane.hasPrefix(ConnectionsText.newestFirst))
    }
}

/// What the list and the pane print of a connection: nothing it says (hard rules 4 and 5).
struct ConnectionValuesTests {
    @Test func `printing a value shows nothing of its words`() {
        var printed = ""
        for connection in ConnectionSamples.states.map(\.connection) {
            let list = ConnectionSamples.list(with: connection)
            for value in [connection, connection.path, connection.facts, list, list.items, list.chips] as [Any] {
                printed += String(describing: value) + String(reflecting: value)
                dump(value, to: &printed)
            }
        }
        let words = ["files.drop", "Claude", "acme", "curl", "203.0", "48213", "OpenClaw", "2001", "Terminal", "0000-"]
        for word in words {
            #expect(!printed.contains(word), "\(word) was printed")
        }
    }

    /// Nine facts have a "?" as the frame draws them, eight and "First seen", which the frame draws too.
    @Test func `the facts that have a question mark are known from the value`() {
        #expect(ConnectionSamples.hold.explained == [
            .process, .pid, .signedBy, .parentChain, .host, .nameFrom, .addressAndPort, .owner, .firstSeen,
        ])
        #expect(ConnectionSamples.anotherAccount.explained == [.host, .addressAndPort, .firstSeen])
    }

    /// The type of each fact is the frame's; words that stand where a fact is missing take `body`.
    @Test func `each fact is set in its type`() {
        for kind in InspectedFact.Kind.allCases {
            #expect(kind.style(isKnown: false, isName: true) == .body, "\(kind)")
        }
        let body: [InspectedFact.Kind] = [.actor, .session, .signedBy, .owner, .category]
        let data: [InspectedFact.Kind] = [
            .process, .pid, .host, .addressAndPort, .firstSeen, .sent, .received, .heldFor,
        ]
        #expect(body.map { $0.style(isKnown: true, isName: true) } == body.map { _ in .body })
        #expect(data.map { $0.style(isKnown: true, isName: true) } == data.map { _ in .data })
        #expect(InspectedFact.Kind.parentChain.style(isKnown: true, isName: false) == .dataSmall)
        #expect(InspectedFact.Kind.nameFrom.style(isKnown: true, isName: false) == .caption)
        #expect(InspectedFact.Kind.host.style(isKnown: true, isName: false) == .body, "This Mac is words")
        #expect(ConnectionPath.Node.style(isActor: true, isWords: false) == .caption)
        #expect(ConnectionPath.Node.style(isActor: false, isWords: true) == .caption)
        #expect(ConnectionPath.Node.style(isActor: false, isWords: false) == .dataSmall)
    }
}
