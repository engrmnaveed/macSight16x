// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

// Samples are for debug builds: previews and tests. A release build has none.
#if DEBUG

    /// C1's hold as the sample day gives it at 09:40, and a prompt for every shape it takes, for previews and the frame
    /// checks. The words are `SightExplain`'s (views.md §12.11); the hosts, addresses and programs are the copy guide's
    /// sample ones and documentation ranges. A name's place comes from how a text is put together, never from
    /// searching it.
    enum HoldSamples {
        typealias Part = ConnectionSamples.Part

        // MARK: Putting texts together

        static func body(_ parts: Part...) -> ActivityCellText {
            ConnectionSamples.text(parts)
        }

        static func caption(_ parts: Part...) -> ActivityCellText {
            ConnectionSamples.text(parts, .caption)
        }

        static func title(_ parts: Part...) -> ActivityCellText {
            ConnectionSamples.text(parts, .title)
        }

        /// A sample hold's identity, by its number.
        static func identity(_ number: Int) -> HoldID {
            HoldID(rawValue: ConnectionSamples.identity(number).rawValue)
        }

        /// The strip's countdown, 24 seconds before the end as C1 has it.
        static let countdown = caption(.words("Stops by itself in 0:24"))

        static let state = HoldPromptState(countdown: countdown)

        // MARK: Parts that several prompts share

        static let held = body(.words("Held"))
        static let agent = Part.name("Claude Code")
        static let project = Part.name("acme-api")
        static let drop = Part.name("files.drop.example")

        static let claudeCode = HoldPromptContent.Who(
            .agent, name: body(agent), project: caption(.quoted("acme-api")),
            tool: caption(.words("through "), .name("curl"))
        )

        static let why = [
            caption(.words("12 seconds earlier it read your AWS credentials file")),
            caption(.words("Upload: 1.2 MB, more than this agent usually sends to a new service")),
            caption(.words("New: no app on this Mac other than a browser has contacted it before")),
        ]

        static func host(_ name: Part, _ caption: String) -> HoldPromptContent.Place {
            HoldPromptContent.Place(InspectedFact.Line(
                ConnectionSamples.text([name], .dataSmall), style: .dataSmall, note: Self.caption(.words(caption))
            ))
        }

        /// "Claude Code tried to send 1.2 MB to an address Sight doesn't recognize."
        static func tried(
            _ amount: String,
            by actor: Part = agent,
            to place: Part = notRecognized
        ) -> ActivityCellText {
            title(actor, .words(" tried to send \(amount) to "), place, .words("."))
        }

        static let notRecognized = Part.words("an address Sight doesn't recognize")

        static func step(_ sentence: [Part]) -> HoldPromptContent.ScopeStep {
            HoldPromptContent.ScopeStep(
                opens: body(.words("Add to scope\u{2026}")),
                sentence: ConnectionSamples.text(sentence),
                confirm: body(.words("Add to scope")),
                back: body(.words("Back"))
            )
        }

        static func pause(_ actor: [Part]) -> ActivityCellText {
            ConnectionSamples.text([.words("Pause ")] + actor)
        }

        static func details(
            host: String? = nil,
            address: String?,
            note: String? = nil,
            ports: String? = nil,
            reason: String = "What Sight noticed about it decided this.",
            signals: [HoldPromptDetails.Signal] = []
        ) -> HoldPromptDetails {
            HoldPromptDetails(
                show: body(.words("Show details")),
                hide: body(.words("Hide details")),
                facts: [
                    host.map { fact(.host, "Host", .name($0)) },
                    address.map { fact(.addressAndPort, "Address and port", .words($0), note: note) }
                        ?? InspectedFact(.addressAndPort, label: "Address and port", lines: [InspectedFact.Line(
                            caption(.words("Not known")), style: .caption, isKnown: false
                        )]),
                ].compactMap(\.self),
                ports: ports.map { caption(.words($0)) },
                reason: caption(.words(reason)),
                signals: signals
            )
        }

        private static func fact(
            _ kind: InspectedFact.Kind,
            _ label: String,
            _ value: Part,
            note: String? = nil
        ) -> InspectedFact {
            InspectedFact(kind, label: label, lines: [InspectedFact.Line(
                ConnectionSamples.text([value], .dataSmall), style: .dataSmall, note: note.map { caption(.words($0)) }
            )])
        }

        static let signals = [
            HoldPromptDetails.Signal(why[0], strength: "Strong"),
            HoldPromptDetails.Signal(why[1], strength: "Medium"),
            HoldPromptDetails.Signal(why[2], strength: "Light"),
        ]

        // MARK: C1's own

        static let notRecognizedPlace = host(
            drop, "Not recognized. No app on this Mac other than a browser has contacted it before."
        )

        static let addsDrop = step(
            [.words("Adds "), drop, .words(" to "), agent, .words("'s scope for "), project, .words(".")]
        )

        /// C1's hold: curl's upload of 1.2 MB in Claude Code's session in acme-api.
        static let upload = HoldPromptContent(
            id: identity(1),
            held: held,
            who: claudeCode,
            sentence: tried("1.2 MB"),
            place: notRecognizedPlace,
            why: why,
            choices: [keepStopped(), allowOnce("This upload goes through."), allowForSession],
            forms: forms(
                [tried("data"), tried("999 bytes")],
                working: [[agent], [leftRunning]], forSession: [allowForSession, allowForRest]
            ),
            scopeStep: addsDrop,
            limit: nil,
            waiting: [],
            pause: pause([agent]),
            details: details(address: "203.0.113.77:443", signals: signals)
        )
    }

#endif
