// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain
import Testing

/// The question before an uninstall, word for word: what goes, what the person decides, and what is said first where
/// the app can't be moved.
struct UninstallQuestionTests {
    static let record = "What it recorded is yours to delete or keep: what each program was connected to and when, "
        + "agents' sessions, and this Mac's vitals."
    static let settings = "Its settings are deleted, and it no longer opens at login."

    @Test func `the question says what goes, then what is the person's to decide`() {
        let question = UninstallQuestion(app: .moves, isDemo: false)
        #expect(question.title == "Uninstall \(SightProduct.name)?")
        #expect(question.lines == ["The app moves to the Trash.", Self.settings, Self.record])
        #expect(question.choices.map(\.label) == [
            "Uninstall and delete the data", "Uninstall and keep the data", "Cancel",
        ])
        #expect(question.choices.map(\.consequence) == [
            "This can't be undone. A backup made earlier may still have a copy.",
            "It stays in your Library folder, and Sight finds it if you install it again. Until then nothing in it is "
                + "deleted, however old it gets.",
            "Nothing changes.",
        ])
        #expect(question.note == nil)
    }

    @Test func `where every account opens the app, the question says that the others lose it`() {
        let question = UninstallQuestion(app: .movesForEveryAccount, isDemo: false)
        #expect(question.lines == UninstallQuestion(app: .moves, isDemo: false).lines + [
            "Other accounts on this Mac lose the app too. What Sight recorded for them stays.",
        ])
    }

    @Test(arguments: [
        (UninstallApp.staysForThisAccount, "The app stays: this account can't remove it. An administrator can."),
        (.staysReadOnly, "The app stays: it runs from a place that can't be changed, such as a disk image."),
        (.staysWithoutTrash, "The app stays: the disk it is on has no Trash. You can delete it yourself in Finder."),
    ])
    func `where the app can't be moved, the question never says uninstall`(app: UninstallApp, line: String) {
        let question = UninstallQuestion(app: app, isDemo: false)
        #expect(question.title == "Remove Sight's settings from this account?")
        #expect(question.lines == [line, Self.settings, Self.record])
        #expect(question.choices.map(\.label) == [
            "Remove the settings and delete the data", "Remove the settings and keep the data", "Cancel",
        ])
        #expect(question.choices[1].consequence == "It stays in your Library folder, and Sight finds it if you open it "
            + "again. Until then nothing in it is deleted, however old it gets.")
        let everything = [question.title] + question.lines + question.choices.flatMap { [$0.label, $0.consequence] }
        #expect(!everything.contains { $0.localizedCaseInsensitiveContains("uninstall") })
        #expect(!everything.contains { $0.contains("moves to the Trash") })
    }

    @Test(arguments: UninstallApp.allCases)
    func `every answer is offered once, and in demo mode only Cancel`(app: UninstallApp) {
        let live = UninstallQuestion(app: app, isDemo: false)
        #expect(live.choices.map(\.answer) == UninstallQuestion.Answer.allCases)
        #expect(live.choices.map(\.isOffered) == [true, true, true])

        let demo = UninstallQuestion(app: app, isDemo: true)
        #expect(demo.choices.filter(\.isOffered).map(\.answer) == [.cancel])
        #expect(demo.note == "Demo mode removes nothing.")
        #expect(demo.choices.map(\.label) == live.choices.map(\.label))
        #expect(demo.lines == live.lines)
    }

    /// Sight looks at which connections there are, and does not see who opened one. So a program *was connected* to a
    /// place, and never connected to it.
    @Test(arguments: UninstallApp.allCases)
    func `the question never says that a program opened a connection`(app: UninstallApp) {
        let question = UninstallQuestion(app: app, isDemo: false)
        let words = (question.lines + question.choices.map(\.consequence)).joined(separator: " ")
        #expect(words.matches(of: /was connected/).count == 1)
        #expect(words.matches(of: /connect/.ignoresCase()).count == 1)
    }
}
