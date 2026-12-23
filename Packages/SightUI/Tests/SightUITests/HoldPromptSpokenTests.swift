// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import Testing

/// What VoiceOver reads for the hold prompt, word for word (views.md §12.13), for the shapes that
/// `HoldPromptAccessibilityTests` does not read whole from the tree; and that nothing printed shows a word of it.
struct HoldPromptSpokenTests {
    @Test func `the strip says that it is held, and for how long`() {
        let strip = HoldPromptSpoken.strip(HoldSamples.address, countdown: HoldSamples.passing.countdown)
        #expect(strip == SpokenElement(label: "Held", value: "Goes through by itself in 0:24"))
    }

    /// A name is read as it is, with no mark round it, and the countdown as it stands when the prompt comes.
    @Test func `a hold is told of in three sentences, as it comes`() {
        #expect(HoldSamples.upload.announcement(countdown: HoldSamples.countdown) == "Held. Claude Code tried to send "
            + "1.2 MB to an address Sight doesn't recognize. Stops by itself in 0:24.")
        #expect(HoldSamples.address.announcement(countdown: HoldSamples.passing.countdown) == "Held. "
            + "\(HoldSamples.address.sentence.spoken) Goes through by itself in 0:24.")
    }

    /// What it is is said for an agent and a bot, whose chip is the only place that has it.
    @Test func `who is a name, then what it is, the project and the program`() {
        let name = HoldSamples.body(.name("Example"))
        let project = HoldSamples.caption(.quoted("acme-api"))
        let tool = HoldSamples.caption(.words("through "), .name("curl"))
        let table: [(who: HoldPromptContent.Who, value: String)] = [
            (.init(.agent, name: name, project: project, tool: tool), "Agent, \u{201C}acme-api\u{201D}, through curl"),
            (.init(.agent, name: name), "Agent"),
            (.init(.bot, name: name, tool: tool), "Bot, through curl"),
            (.init(.other, name: name, project: project), "\u{201C}acme-api\u{201D}"),
            (.init(.other, name: name), ""),
            (.init(.system, name: name), ""),
        ]
        for row in table {
            #expect(HoldPromptSpoken.who(row.who) == SpokenElement(label: "Example", value: row.value))
        }
    }

    @Test func `where is the place, its service and what is known of it`() {
        let table: [(prompt: HoldPromptContent, value: String)] = [
            (HoldSamples.address, "198.51.100.24, It has no name, only an address."),
            (HoldSamples.service, "api.github.com, GitHub"),
            (
                HoldSamples.long,
                "\u{2026}paypal-com-account-verification-secure-login-update.example, An Example Package Registry Of "
                    + "Some Size, No app on this Mac other than a browser has contacted it before."
            ),
        ]
        for row in table {
            #expect(HoldPromptSpoken.place(row.prompt.place) == SpokenElement(label: "Where", value: row.value))
        }
    }

    @Test func `a lasting answer in the details says how long it lasts at most`() throws {
        let session = HoldSamples.allowForSession
        let detail = try #require(session.detail)
        #expect(HoldPromptSpoken.detail(session, detail)
            == SpokenElement(label: "Allow for this session", value: "At most 24 hours."))
        #expect(HoldSamples.allowForRest.detail == nil, "its own line says it already")
    }

    @Test func `the decision is its reason alone where no signal is among it`() {
        #expect(HoldPromptSpoken.decision(HoldSamples.address.details)
            == SpokenElement(label: "Decision", value: "A rule you set decided this."))
    }

    // MARK: Nothing is printed

    /// The words can name the site a browser's hold is about, so none is in a log, a crash report or a test's output.
    @Test func `printing or dumping a prompt shows none of its words`() {
        let prompt = HoldSamples.long
        let values: [Any] = [
            prompt, prompt.who, prompt.place, prompt.choices, prompt.scopeStep as Any, prompt.forms,
            prompt.forms.answers, prompt.details, prompt.details.facts, prompt.details.signals.map(\.text),
            HoldSamples.addingWithEveryLine,
        ]
        let words = ["Nothing", "paypal", "project-with", "example-tool", "An Example", "credentials", "scope for"]
        for value in values {
            var printed = String(describing: value) + String(reflecting: value)
            dump(value, to: &printed)
            for word in words {
                #expect(!printed.contains(word), "\(type(of: value)) shows \(word)")
            }
        }
    }
}
