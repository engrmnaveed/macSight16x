// SPDX-License-Identifier: Apache-2.0

// Samples are for debug builds: previews and tests. A release build has none.
#if DEBUG

    /// A hold as long as one comes, and one with any names.
    extension HoldSamples {
        /// Every name of a hold that comes from outside.
        struct Names {
            let program: String
            /// Whether the program calls itself what the product's own words say, so that they name it as a program.
            var isLookAlike = false
            let project: String
            let tool: String
            let host: String
            let service: String

            /// One name everywhere but in the host, whose letters cannot be any.
            static func all(_ name: String, isLookAlike: Bool = false) -> Self {
                Self(
                    program: name, isLookAlike: isLookAlike, project: name, tool: name,
                    host: ConnectionSamples.longHostCut, service: name
                )
            }
        }

        /// A program that calls itself what the prompt itself says, on its way to a known service whose host the
        /// answers name: every name as long as names come, and every line there is of what waits.
        static let long = named(Names(
            program: "Nothing leaves Keep stopped is the one t", project: ConnectionSamples.longProject,
            tool: ConnectionSamples.longProgram, host: ConnectionSamples.longHostCut,
            service: ConnectionSamples.longService
        ))

        /// `long` with a name everywhere that is too wide for its room, and a program that reads as another.
        static let wide = named(.all(String(repeating: "W", count: 40), isLookAlike: true))

        /// `long` with other names, and with other reasons where they are given.
        static func named(_ names: Names, why: [ActivityCellText] = HoldSamples.why) -> HoldPromptContent {
            let (first, inside) = programWords(names)
            let project = Part.name(names.project), host = Part.name(names.host), service = Part.name(names.service)
            let session = forSession(
                [.words("Allows "), host, .words(" until ")] + inside + [.words(" stops working in "), project]
                    + [.words(".")]
            )
            let sentences = ["data", "999 bytes"].map {
                ConnectionSamples.text(first + [.words(" tried to send \($0) to "), service, .words(".")], .title)
            }
            return HoldPromptContent(
                id: identity(6),
                held: held,
                who: HoldPromptContent.Who(
                    .agent, name: ConnectionSamples.text(first), project: caption(.quoted(names.project)),
                    tool: caption(.words("through "), .name(names.tool))
                ),
                sentence: sentences[0],
                place: place(host, service: service),
                why: why,
                choices: [
                    keepStopped(first, hadSent: true), allowOnce("These 32 connections go through."), session,
                ],
                forms: forms(sentences, working: [first, [leftRunning]], forSession: [session, allowForRest(host)]),
                scopeStep: step(
                    [.words("Adds "), service, .words(", with every address of its own, to ")]
                        // A name with words before it takes no "'s".
                        + (names.isLookAlike ? [.words("its scope for ")] : inside + [.words("'s scope for ")])
                        + [project, .words(".")]
                ),
                limit: nil,
                waiting: everyWaitingLine,
                pause: pause(inside),
                details: details(
                    host: ConnectionSamples.longHost, address: ConnectionSamples.longAddress,
                    note: "The first connection's.", ports: everyPort, signals: signals + signals
                )
            )
        }

        /// The program as it begins a sentence and as it stands inside one. A name that could be words is spoken in
        /// quotation marks.
        private static func programWords(_ names: Names) -> (first: [Part], inside: [Part]) {
            let name = Part.quoted(names.program)
            guard names.isLookAlike else { return ([name], [name]) }
            return ([.words("A program named "), name], [.words("a program named "), name])
        }

        private static func place(_ host: Part, service: Part) -> HoldPromptContent.Place {
            HoldPromptContent.Place(
                InspectedFact.Line(
                    ConnectionSamples.text([host], .dataSmall), style: .dataSmall,
                    note: caption(.words("No app on this Mac other than a browser has contacted it before."))
                ),
                service: caption(service)
            )
        }

        private static let everyWaitingLine = [
            "32 connections are waiting, on ports 22, 80, 443, and 29 more.",
            "Together these connections tried to send at least 1.2 MB.",
            "At least 48 KB had already been sent.",
            "The reasons are the first connection's.",
            "15 more holds for the same place are waiting. Keep stopped covers them too.",
        ].map { caption(.words($0)) }

        /// Thirty-two ports, as many as one hold can have.
        private static let everyPort: String = {
            let ports = [22, 80, 443] + (4 ..< 32).map { 50000 + $0 * 317 } + [65535]
            return "Ports " + ports.map(String.init).joined(separator: ", ") + "."
        }()
    }

#endif
