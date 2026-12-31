// SPDX-License-Identifier: Apache-2.0

import SightExplain
import SightPresentation
@testable import SightUI
import Testing

/// Hold the reference pictures to the uninstall's words. A button sends the answer it stands beside.
struct UninstallPageTests {
    private typealias Page = UninstallPage<UninstallPress>

    @Test func `the row has the words of E6 for this release`() {
        #expect(UninstallRow() == UninstallSamples.row)
    }

    @Test(arguments: UninstallApp.allCases, [false, true])
    func `each question gives the exact choices in order`(app: UninstallApp, demo: Bool) {
        let question = UninstallQuestion(app: app, isDemo: demo)
        let page = Page(question)
        #expect(page.title == question.title)
        #expect(page.lines == question.lines)
        #expect(page.caption == question.note)
        #expect(page.buttons.map(\.label) == question.choices.map(\.label))
        #expect(page.buttons.map(\.action) == question.choices.map { .answer($0.answer) })
        #expect(page.buttons.map(\.consequence) == question.choices.map(\.consequence))
        #expect(page.buttons.map(\.enabled) == question.choices.map(\.isOffered))
        #expect(page.buttons.map(\.style) == [.delete, .plain, .cancel])
        #expect(page.dismiss == .answer(.cancel))
        if app.canMove, !demo || app == .moves {
            let sample = UninstallSamples.question(shared: app == .movesForEveryAccount, demo: demo)
            #expect(sample == picture(page))
        }
    }

    @Test(arguments: [nil, UninstallProgress.cancellingUpdate, .finishingEarlierDeletion])
    func `only Cancel is offered before removal`(progress: UninstallProgress?) {
        let question = UninstallQuestion(app: .moves, isDemo: false)
        let page = Page(preparing: progress, question: question)
        #expect(page.title == progress?.text)
        #expect(page.buttons.map(\.label) == question.choices.filter { $0.answer == .cancel }.map(\.label))
        #expect(page.buttons.map(\.action) == [.cancel])
        #expect(page.dismiss == .cancel)
    }

    @Test func `both last windows use only the already prepared words`() {
        let success = UninstallNotice(.finished(app: .inTrash, record: .deleted, leftovers: []))
        let left = UninstallNotice(.finished(
            app: .couldNotMove, record: .deletedButNotFolder, leftovers: Set(UninstallLeftover.allCases)
        ))
        #expect(picture(Page(success)) == UninstallSamples.success)
        #expect(picture(Page(left)) == UninstallSamples.left)
    }

    @Test(arguments: [
        UninstallEnding.loginItemStillOn, .linkedRecordNotOpen(.file), .updateUnderWay,
        .didNotStop(loginItemLeftOff: true), .recordLeft(loginItemLeftOff: false),
        .finished(app: .inTrash, record: .kept, leftovers: [.settings]),
    ])
    func `the notice offers only the actions it names`(ending: UninstallEnding) {
        let notice = UninstallNotice(ending)
        let page = Page(notice)
        #expect(page.title == notice.title)
        #expect(page.lines == notice.lines)
        #expect(page.paths == notice.paths)
        #expect(page.caption == notice.caption)
        #expect(page.buttons.map(\.label) == notice.buttons.map(\.label))
        #expect(page.buttons.map(\.action) == notice.buttons.map { .notice($0.action) })
        #expect(page.dismiss == (ending.hasStopped ? nil : .closeNotice))
    }

    /// As with the update pictures the sample buttons are identified by their labels.
    private func picture(_ page: Page) -> UninstallSamples.Page {
        UninstallSamples.Page(
            title: page.title, lines: page.lines, paths: page.paths, caption: page.caption,
            buttons: page.buttons.map { button in
                .init(
                    button.label, action: button.label, style: button.style, consequence: button.consequence,
                    enabled: button.enabled
                )
            },
            dismiss: page.dismiss == nil ? nil : page.buttons.last?.label
        )
    }
}
