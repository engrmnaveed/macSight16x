// SPDX-License-Identifier: Apache-2.0

// Samples are for debug builds: previews and tests. A release build has none.
#if DEBUG

    /// The other shapes the hold prompt takes, none of which a frame draws.
    extension HoldSamples {
        // MARK: What C1's hold can become while it waits

        /// C1's hold with other answers and lines: who tried what stays what it was.
        private static func changed(
            _ choices: [HoldPromptContent.Choice],
            sentence: ActivityCellText = upload.sentence,
            waiting: [ActivityCellText] = [],
            details: HoldPromptDetails = upload.details
        ) -> HoldPromptContent {
            HoldPromptContent(
                id: upload.id, held: held, who: claudeCode, sentence: sentence, place: notRecognizedPlace, why: why,
                choices: choices, forms: upload.forms, scopeStep: addsDrop, limit: nil, waiting: waiting,
                pause: pause([agent]), details: details
            )
        }

        /// Once more connections joined it and two other holds came to share its prompt.
        static let several = changed(
            [keepStopped(hadSent: true), allowOnce("These 3 connections go through."), allowForSession],
            sentence: tried("data"),
            waiting: [
                caption(.words("3 connections are waiting, on ports 443 and 8443.")),
                caption(.words("Together these connections tried to send at least 1.2 MB.")),
                caption(.words("At least 48 KB had already been sent.")),
                caption(.words("The reasons are the first connection's.")),
                caption(.words("2 more holds for the same place are waiting. Keep stopped covers them too.")),
            ],
            details: details(address: "203.0.113.9:443", note: "The first connection's.", signals: signals)
        )

        /// Once the program gave up: there is nothing left to allow once.
        static let gaveUp = changed([keepStopped(), allowForSession], waiting: [
            caption(.name("curl"), .words(" gave up waiting. Your answer still counts if it tries again.")),
        ])

        /// Once the agent has exited and left a program running.
        static let exited = changed([keepStopped([leftRunning]), allowOnce("This upload goes through."), allowForRest])

        // MARK: Other holds

        /// An address with no name, held at its start by a rule of the person's on an app: it goes through when nobody
        /// answers, and two answers are left.
        static let address: HoldPromptContent = {
            let app = Part.name("Zoom")
            let sentence = title(app, .words(" tried to reach an address Sight doesn't recognize."))
            return HoldPromptContent(
                id: identity(3),
                held: held,
                who: HoldPromptContent.Who(.other, name: body(app)),
                sentence: sentence,
                place: host(.words("198.51.100.24"), "It has no name, only an address."),
                why: [],
                choices: [keepStopped([app]), allowOnce("This connection goes through.")],
                forms: forms([sentence], working: [[app]]),
                scopeStep: nil,
                limit: caption(.words(
                    "A lasting answer would cover everything at this address, so Sight can only allow it once."
                )),
                waiting: [],
                pause: pause([app]),
                details: details(address: "198.51.100.24:443", reason: "A rule you set decided this.")
            )
        }()

        /// Connections of a bot whose destination cannot be seen: why an answer is missing, and what waits besides.
        static let nowhere: HoldPromptContent = {
            let bot = Part.name("OpenClaw")
            let sentence = title(bot, .words(" tried to reach an address Sight can't see."))
            return HoldPromptContent(
                id: identity(5),
                held: held,
                who: HoldPromptContent.Who(.bot, name: body(bot)),
                sentence: sentence,
                place: HoldPromptContent.Place(InspectedFact.Line(
                    body(.words("Not known")), style: .body,
                    note: caption(.words("Sight can't see where this goes.")), isKnown: false
                )),
                why: [],
                choices: [keepStopped([bot]), allowOnce("These 2 connections go through.")],
                forms: forms([sentence], working: [[bot]]),
                scopeStep: nil,
                limit: caption(.words("Sight can't see where this goes, so it can only allow it once.")),
                waiting: [
                    caption(.words("2 connections are waiting.")),
                    caption(.words("Sight doesn't know how much all of them would send.")),
                ],
                pause: pause([bot]),
                details: details(address: "Not known")
            )
        }()

        /// A known service, for a bot with no project, whose step for the scope covers the whole service.
        static let service: HoldPromptContent = {
            let bot = Part.name("OpenClaw"), service = Part.name("GitHub"), host = Part.name("api.github.com")
            let sentence = title(bot, .words(" tried to reach "), service, .words("."))
            let session = forSession(
                [.words("Allows "), host, .words(" until this session of "), bot, .words(" ends.")]
            )
            return HoldPromptContent(
                id: identity(4),
                held: held,
                who: HoldPromptContent.Who(.bot, name: body(bot)),
                sentence: sentence,
                place: HoldPromptContent.Place(
                    InspectedFact.Line(ConnectionSamples.text([host], .dataSmall), style: .dataSmall),
                    service: caption(service)
                ),
                why: [caption(.words("New for this bot"))],
                choices: [keepStopped([bot]), allowOnce("This connection goes through."), session],
                forms: forms([sentence], working: [[bot], [leftRunning]], forSession: [session, allowForRest(host)]),
                scopeStep: step([
                    .words("Adds "), service, .words(", with every address of its own, to "), bot,
                    .words("'s scope, for every project without a scope of its own."),
                ]),
                limit: nil,
                waiting: [],
                pause: pause([bot]),
                details: details(address: "192.0.2.41:443")
            )
        }()

        // MARK: What changes besides the words

        /// The strip of a hold that goes through when nobody answers.
        static let passing = HoldPromptState(countdown: caption(.words("Goes through by itself in 0:24")))

        static let adding = HoldPromptState(countdown: countdown, isAddingToScope: true)

        /// After an answer that could not be carried out.
        static let refused = HoldPromptState(countdown: countdown, lines: [body(.words(
            "Sight couldn't make that change, so it's still held. You can allow it once or keep it stopped."
        ))])

        /// While the program opens and closes connections, so that no answer that allows counts.
        static let changing = HoldPromptState(countdown: countdown, lines: [body(.words(
            "This keeps changing. You can keep it stopped now, or allow it after a second with no change."
        ))])

        /// While an answer is held back, with the line above the answers that says so. Its words are a stand-in: those
        /// of the product come with the panel (views.md §12.13).
        static let heldBack = HoldPromptState(
            countdown: countdown,
            heldBack: caption(.words("Allowing counts again in a moment. Keep stopped works now."))
        )

        /// The step for the scope with every line it can have: an earlier Add to scope that may still apply, what the
        /// step adds has changed, and the prompt keeps changing.
        static let addingWithEveryLine = HoldPromptState(countdown: countdown, isAddingToScope: true, lines: [
            notUndone,
            body(.words("What this adds has changed, so nothing was added. Read it again.")),
            body(.words(
                "This keeps changing. You can go back and keep it stopped, or add it after a second with no change."
            )),
        ])

        /// Where the change of an answer that did not count may still apply.
        static let notUndone = body(.words(
            "Your Add to scope didn't count, but what it added may still apply. Sight keeps trying to undo it."
        ))

        static let tooLate = body(.words("It had already stopped by itself. Nothing was allowed."))
    }

#endif
