// SPDX-License-Identifier: Apache-2.0

// Samples are for debug builds: previews and tests. A release build has none.
#if DEBUG

    /// The answers of the sample holds, and everything each can come to say.
    extension HoldSamples {
        static let atMostADay = caption(.words("At most 24 hours."))

        /// Who keeps working once the agent of a session has exited.
        static let leftRunning = Part.words("What its session left running")

        static func keepStopped(_ actor: [Part] = [agent], hadSent: Bool = false) -> HoldPromptContent.Choice {
            let stopped = Part.words(hadSent ? "Nothing more leaves. " : "Nothing leaves. ")
            return HoldPromptContent.Choice(
                .keepStopped, label: body(.words("Keep stopped")),
                consequence: ConnectionSamples.text([stopped] + actor + [.words(" keeps working.")], .caption)
            )
        }

        static func allowOnce(_ what: String) -> HoldPromptContent.Choice {
            HoldPromptContent.Choice(
                .allowOnce, label: body(.words("Allow once")),
                consequence: caption(.words("\(what) The next one is held again."))
            )
        }

        static func forSession(_ parts: [Part], detail: Bool = true) -> HoldPromptContent.Choice {
            HoldPromptContent.Choice(
                .allowForSession, label: body(.words("Allow for this session")),
                consequence: ConnectionSamples.text(parts, .caption),
                detail: detail ? atMostADay : nil
            )
        }

        static let allowForSession = forSession(
            [.words("Allowed until "), agent, .words(" stops working in "), project, .words(".")]
        )

        /// The same answer once the agent has exited.
        static let allowForRest = forSession(
            [.words("Allowed for what its session left running, for at most 24 hours.")], detail: false
        )

        /// And where it names the host.
        static func allowForRest(_ host: Part) -> HoldPromptContent.Choice {
            forSession(
                [.words("Allows "), host, .words(" for what its session left running, for at most 24 hours.")],
                detail: false
            )
        }

        // MARK: What they can come to say

        /// What a hold can come to say while it waits, as `SightExplain` gives it (`HoldText.Forms`): its sentences,
        /// who keeps working before and after the session's agent exits, and what it says of the session.
        static func forms(
            _ sentences: [ActivityCellText],
            working: [[Part]],
            forSession: [HoldPromptContent.Choice] = []
        ) -> HoldPromptForms {
            let stopped = working.flatMap { [keepStopped($0), keepStopped($0, hadSent: true)] }
            let once = [
                allowOnce("This upload goes through."), allowOnce("This connection goes through."),
                allowOnce("These 32 connections go through."),
            ]
            return HoldPromptForms(sentences: sentences, answers: [stopped, once, forSession].compactMap(form))
        }

        private static func form(_ choices: [HoldPromptContent.Choice]) -> HoldPromptForms.Answer? {
            choices.first.map {
                HoldPromptForms.Answer($0.answer, label: $0.label, consequences: choices.map(\.consequence))
            }
        }
    }

#endif
