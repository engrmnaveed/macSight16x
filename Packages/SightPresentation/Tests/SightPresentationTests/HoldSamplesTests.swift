// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import SightPolicy
@testable import SightPresentation
@testable import SightUI
import Testing

/// The hold prompt's samples, which the previews and the reference images draw and the view's tests measure (views.md
/// §12.13), against what the app draws of such a hold (`HoldPromptContent.init(_:)`), as whole values: every word,
/// every reading, every name's place, and every type. So a sample cannot say what the prompt does not, and the room the
/// view keeps is measured on the words it is given.
@Suite(.hangCeiling)
struct HoldSamplesTests {
    struct Sample: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let drawn: HoldPromptContent
        let hold: @Sendable () throws -> HoldSampleFacts
    }

    static let samples = [
        Sample(testDescription: "upload", drawn: HoldSamples.upload) { try .uploading() },
        Sample(testDescription: "several", drawn: HoldSamples.several) { try .severalConnections() },
        Sample(testDescription: "gave up", drawn: HoldSamples.gaveUp) { try .gaveUp() },
        Sample(testDescription: "exited", drawn: HoldSamples.exited) { try .exited() },
        Sample(testDescription: "address", drawn: HoldSamples.address) { try .address() },
        Sample(testDescription: "nowhere", drawn: HoldSamples.nowhere) { try .nowhere() },
        Sample(testDescription: "service", drawn: HoldSamples.service) { try .service() },
        Sample(testDescription: "long", drawn: HoldSamples.long) { try .long() },
        // The shape of `HoldSamples.wide`, whose forty wide letters no reserved name has.
        Sample(testDescription: "long, reads as another", drawn: HoldSamples.named(HoldSamples.Names(
            program: readsAsAnother, isLookAlike: true, project: ConnectionSamples.longProject,
            tool: ConnectionSamples.longProgram, host: ConnectionSamples.longHostCut,
            service: ConnectionSamples.longService
        ))) { try .long(readsAsAnother) },
    ]

    /// A name that the product's own words begin with, so that they name it as a program.
    static let readsAsAnother = "A Program With A Name As Long As One Can"

    @Test(arguments: samples)
    func `a sample is what the app draws of such a hold`(_ sample: Sample) throws {
        // One thing differs, on purpose: the long one's details have more signals than any decision has.
        let hasMoreSignals = sample.testDescription.hasPrefix("long")
        let made = try HoldPromptContent(sample.hold().text())
        let app = Self.with(
            id: sample.drawn.id, signals: hasMoreSignals ? sample.drawn.details.signals : made.details.signals, made
        )
        let parts = Self.parts(app), shown = Self.parts(sample.drawn)
        for name in parts.map(\.name) + shown.map(\.name).filter({ name in !parts.contains { $0.name == name } }) {
            let words = parts.first { $0.name == name }?.text ?? "nothing"
            #expect(words == shown.first { $0.name == name }?.text ?? "nothing", "\(name)")
        }
        // The whole values: whatever the list above does not name, such as the type a name is drawn in.
        #expect(app == sample.drawn)
        #expect(!hasMoreSignals || made.details.signals == Array(sample.drawn.details.signals.prefix(3)))
    }

    /// The same prompt under a sample's identity, and with its signals.
    static func with(
        id: HoldID,
        signals: [HoldPromptDetails.Signal],
        _ prompt: HoldPromptContent
    ) -> HoldPromptContent {
        let details = prompt.details
        return HoldPromptContent(
            id: id, held: prompt.held, who: prompt.who, sentence: prompt.sentence, place: prompt.place,
            why: prompt.why, choices: prompt.choices, forms: prompt.forms, scopeStep: prompt.scopeStep,
            limit: prompt.limit, waiting: prompt.waiting, pause: prompt.pause,
            details: HoldPromptDetails(
                show: details.show, hide: details.hide, facts: details.facts, ports: details.ports,
                reason: details.reason, signals: signals
            )
        )
    }

    /// The words of a part as drawn, each name in braces, then as VoiceOver reads them, and the type they are made in.
    private static func words(_ text: ActivityCellText?) -> String {
        guard let text else { return "nothing" }
        let drawn = text.text.runs.map { run in
            let words = String(text.text[run.range].characters)
            return run.font == nil ? words : "{\(words)}"
        }
        return "[\(drawn.joined())] read [\(text.spoken)]"
    }

    // MARK: Every part of it

    /// Every part but its identity, by name. Only sample text is ever printed here.
    static func parts(_ prompt: HoldPromptContent) -> [(name: String, text: String)] {
        var parts = [
            ("held", words(prompt.held)),
            ("who", "\(prompt.who.actor)"),
            ("who.name", words(prompt.who.name)),
            ("who.project", words(prompt.who.project)),
            ("who.tool", words(prompt.who.tool)),
            ("sentence", words(prompt.sentence)),
            ("place", line(prompt.place.name)),
            ("place.service", words(prompt.place.service)),
            ("limit", words(prompt.limit)),
            ("pause", words(prompt.pause)),
            ("step.opens", words(prompt.scopeStep?.opens)),
            ("step.sentence", words(prompt.scopeStep?.sentence)),
            ("step.confirm", words(prompt.scopeStep?.confirm)),
            ("step.back", words(prompt.scopeStep?.back)),
        ]
        parts += numbered("why", prompt.why.map(words)) + numbered("waiting", prompt.waiting.map(words))
        parts += numbered("choice", prompt.choices.map { choice in
            "\(choice.answer) \(words(choice.label)) \(words(choice.consequence)) \(words(choice.detail))"
        })
        parts += numbered("form of the sentence", prompt.forms.sentences.map(words))
        parts += numbered("forms of an answer", prompt.forms.answers.map { form in
            "\(form.answer) \(words(form.label)) " + form.consequences.map(words).joined(separator: " ")
        })
        let details = prompt.details
        parts += [
            ("details.show", words(details.show)), ("details.hide", words(details.hide)),
            ("details.ports", words(details.ports)), ("details.reason", words(details.reason)),
        ]
        parts += numbered("fact", details.facts.map { fact in
            "\(fact.id) \(fact.label) \(String(describing: fact.mark)) \(String(describing: fact.help)) "
                + fact.lines.map(line).joined(separator: " ")
        })
        parts += numbered("signal", details.signals.map { "\(words($0.text)) \($0.strength ?? "no strength")" })
        return parts
    }

    private static func line(_ line: InspectedFact.Line) -> String {
        "\(words(line.text)) \(line.style) known: \(line.isKnown) note: \(words(line.note))"
    }

    private static func numbered(_ name: String, _ texts: [String]) -> [(name: String, text: String)] {
        texts.enumerated().map { ("\(name) \($0.offset)", $0.element) }
    }
}
