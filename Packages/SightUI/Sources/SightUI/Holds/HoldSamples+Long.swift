// SPDX-License-Identifier: Apache-2.0

// Samples are for debug builds: previews and tests. A release build has none.
#if DEBUG

    /// A hold as long as one comes.
    extension HoldSamples {
        /// A program that calls itself what the prompt itself says, on its way to a known service whose host the
        /// answers name: every name as long as names come, and every line there is of what waits.
        static let long: HoldPromptContent = {
            let program = Part.name("Nothing leaves Keep stopped is the one t")
            let project = Part.name(ConnectionSamples.longProject)
            let host = Part.name(ConnectionSamples.longHostCut)
            let service = Part.name(ConnectionSamples.longService)
            let session = forSession(
                .words("Allows "), host, .words(" until "), program, .words(" stops working in "), project, .words(".")
            )
            let rest = forSession(
                .words("Allows "), host, .words(" for what its session left running, for at most 24 hours."),
                detail: false
            )
            return HoldPromptContent(
                id: identity(6),
                held: held,
                who: HoldPromptContent.Who(
                    .agent, name: body(program), project: caption(.quoted(ConnectionSamples.longProject)),
                    tool: caption(.words("through "), .name(ConnectionSamples.longProgram))
                ),
                sentence: tried("data", by: program, to: service),
                place: HoldPromptContent.Place(
                    InspectedFact.Line(
                        ConnectionSamples.text([host], .dataSmall), style: .dataSmall,
                        note: caption(.words("No app on this Mac other than a browser has contacted it before."))
                    ),
                    service: caption(service)
                ),
                why: why,
                choices: [
                    keepStopped(program, hadSent: true), allowOnce("These 32 connections go through."), session,
                ],
                forms: forms(
                    [tried("data", by: program, to: service), tried("999 bytes", by: program, to: service)],
                    working: [program, leftRunning], forSession: [session, rest]
                ),
                scopeStep: step(
                    .words("Adds "), service, .words(", with every address of its own, to "), program,
                    .words("'s scope for "), project, .words(".")
                ),
                limit: nil,
                waiting: [
                    caption(.words("32 connections are waiting, on ports 22, 80, 443, and 29 more.")),
                    caption(.words("Together these connections tried to send at least 1.2 MB.")),
                    caption(.words("At least 48 KB had already been sent.")),
                    caption(.words("The reasons are the first connection's.")),
                    caption(.words("15 more holds for the same place are waiting. Keep stopped covers them too.")),
                ],
                pause: pause(program),
                details: details(
                    host: ConnectionSamples.longHost, address: ConnectionSamples.longAddress,
                    note: "The first connection's.", ports: everyPort, signals: signals + signals
                )
            )
        }()

        /// Thirty-two ports, as many as one hold can have.
        private static let everyPort = "Ports " + (0 ..< 32).map { String(50000 + $0 * 317) }.joined(separator: ", ")
            + "."
    }

#endif
