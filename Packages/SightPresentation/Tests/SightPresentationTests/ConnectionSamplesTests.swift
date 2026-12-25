// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightExplain
@testable import SightPresentation
@testable import SightUI
import Testing

/// The inspector's samples, which the previews and the reference images draw and the spoken tests read (views.md
/// §15.8), against what the app makes of such a connection, as whole values: every word, every reading, every name's
/// place, type, mark and "?". So a sample cannot say what the inspector does not, and a fault in the mapping shows in
/// every state it touches.
@Suite(.hangCeiling)
@MainActor
struct ConnectionSamplesTests {
    /// A state of the pane, by its name in `ConnectionSamples.states`, and the content the app words for it.
    struct State: Sendable, CustomTestStringConvertible {
        let name: String
        let content: @MainActor @Sendable () throws -> InspectorContent

        var testDescription: String {
            name
        }
    }

    nonisolated static let states = [
        State(name: "Stopped") { try ConnectionSampleFacts.hold(at: ConnectionSampleFacts.at(10, 2)) },
        // 12 seconds into the hold.
        State(name: "Held") { try ConnectionSampleFacts.hold(at: ConnectionSampleFacts.at(9, 40, 19)) },
        State(name: "Every field known") { try ConnectionSampleFacts.known() },
        State(name: "No field known") { try ConnectionSampleFacts.notKnown() },
        State(name: "Name hidden") { try ConnectionSampleFacts.nameHidden() },
        State(name: "Another account") { try ConnectionSampleFacts.anotherAccount() },
        State(name: "This Mac") { try ConnectionSampleFacts.thisMac() },
        State(name: "Long") { try ConnectionSampleFacts.long() },
    ]

    /// The sample of a state. The long one differs from the app in one thing, on purpose: it draws a host whole that
    /// the inspector's words cut at its head, to try the view with more than it is given. It is compared with the host
    /// as the words cut it.
    private static func sample(_ state: State) throws -> InspectedConnection {
        if state.name == "Long" {
            return ConnectionSamples.long(host: ConnectionSamples.longHostCut)
        }
        return try #require(ConnectionSamples.states.first { $0.name == state.name }?.connection, "no such sample")
    }

    @Test(arguments: states)
    func `a sample is what the app draws of such a connection`(_ state: State) throws {
        let sample = try Self.sample(state)
        let drawn = try InspectedConnection(state.content(), id: sample.id)
        let differences = Self.differences(drawn, sample)
        #expect(differences.isEmpty, "\(differences.joined(separator: "\n"))")
        // The whole values: whatever the list above does not name.
        #expect(drawn == sample)
    }

    @Test func `every sample has its connection here`() {
        #expect(ConnectionSamples.states.map(\.name) == Self.states.map(\.name))
        #expect(ConnectionSamples.states.last?.connection == ConnectionSamples.long(host: ConnectionSamples.longHost))
    }

    /// The samples' list draws a connection's row from its path; the app makes the row from the same content.
    @Test(arguments: states)
    func `a sample's row is what the app lists of such a connection`(_ state: State) throws {
        let sample = try Self.sample(state)
        let row = try #require(ConnectionSamples.list(with: sample).items.first { $0.id == sample.id })
        let listed = try ConnectionListItem(state.content(), id: sample.id, firstSeen: row.time)
        #expect(listed.remote == row.remote, "\(listed.remote.spoken) and \(row.remote.spoken)")
        #expect(listed == row)
    }

    // MARK: What differs, in words

    /// Each part that differs, as the app has it and as the sample does. Only sample text is ever printed here.
    private static func differences(_ drawn: InspectedConnection, _ sample: InspectedConnection) -> [String] {
        let drawn = parts(drawn), sample = parts(sample)
        let names = drawn.map(\.name) + sample.map(\.name).filter { name in !drawn.contains { $0.name == name } }
        return names.compactMap { name in
            let app = drawn.first { $0.name == name }?.text ?? "nothing"
            let shown = sample.first { $0.name == name }?.text ?? "nothing"
            return app == shown ? nil : "\(name)\n    app:    \(app)\n    sample: \(shown)"
        }
    }

    private static func parts(_ connection: InspectedConnection) -> [(name: String, text: String)] {
        let path = connection.path
        var parts = [(name: "path", text: "\(String(describing: path.mark)) \(path.verdict) \(path.verdictText)")]
        for (name, node) in [
            ("actor", Optional(path.actor)), ("process", path.process), ("host", path.host), ("address", path.address),
        ] {
            guard let node else { continue }
            parts.append(("path.\(name)", "\(words(node.title)) \(node.style) known: \(node.isKnown)"))
            parts.append(("path.\(name).caption", words(node.caption)))
        }
        parts.append(("summary", words(connection.summary)))
        for fact in connection.facts {
            let help = fact.help.map { "\($0.name) \($0.text)" } ?? "no help"
            parts.append(("\(fact.id)", "\(fact.label), \(String(describing: fact.mark)), \(help)"))
            for (place, line) in fact.lines.enumerated() {
                parts.append(("\(fact.id).\(place)", "\(words(line.text)) \(line.style) known: \(line.isKnown)"))
                parts.append(("\(fact.id).\(place).note", words(line.note)))
            }
        }
        let titles = [connection.who, connection.place, connection.amount].map(\.title)
        parts.append(("fixed words", titles.joined(separator: ", ") + ", " + connection.closing))
        return parts
    }

    /// A text as drawn, each name in braces, then as VoiceOver reads it.
    private static func words(_ text: ActivityCellText?) -> String {
        guard let text else { return "nothing" }
        let drawn = text.text.runs.map { run in
            let words = String(text.text[run.range].characters)
            return run.font == nil ? words : "{\(words)}"
        }
        return "[\(drawn.joined())] read [\(text.spoken)]"
    }
}
