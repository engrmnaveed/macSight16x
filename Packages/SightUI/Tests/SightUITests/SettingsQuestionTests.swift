// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// A question of Settings before something is done (docs/engineering/views.md §20.7), as it is laid out, read and
/// answered.
@Suite(.readsAccessibilityTree) @MainActor
struct SettingsQuestionTests {
    /// What the answers told the app, in order.
    @MainActor
    private final class Asked {
        var log: [String] = []
    }

    private let asked = Asked()

    /// A question of each kind, as it can be asked.
    nonisolated static let questions = [
        PrivacyAndDataSamples.deleteQuestion, BrowserListSamples.adding.question, BrowserListSamples.removing.question,
    ].compactMap(\.self)

    @Test func `there is a question of each kind here`() {
        #expect(Self.questions.map(\.id) == SettingsQuestion.Kind.allCases)
    }

    private func tree(_ question: SettingsQuestion) -> AccessibilityTree {
        AccessibilityTree(SettingsQuestionView(
            question: question,
            confirm: { [asked] in asked.log.append("yes") },
            cancel: { [asked] in asked.log.append("no") }
        ))
    }

    // MARK: What is read

    @Test(arguments: questions)
    func `the question is read first, then what follows, then the two answers`(question: SettingsQuestion) {
        #expect(tree(question).elements.map(\.words) == ["AXHeading | \(question.title.spoken)"]
            + question.lines.map { "AXStaticText | \($0)" }
            + ["AXButton | \(question.confirm)", "AXButton | \(question.cancel)"])
    }

    // MARK: What is pressed

    @Test(arguments: questions)
    func `the Return key and Escape are both the answer that changes nothing`(question: SettingsQuestion) {
        let tree = tree(question)
        #expect(asked.log.isEmpty, "the question answered itself")
        // The space bar presses what has the focus. Where macOS puts it by itself is for a person to see (§20.8).
        #expect(!tree.tookFocus, "the question asked for the keyboard")
        #expect(tree.takesShortcut("\r", code: 36))
        #expect(asked.log == ["no"])
        #expect(tree.takesShortcut("\u{1B}", code: 53))
        #expect(asked.log == ["no", "no"])
        // Nor does any other way to say yes with a key.
        #expect(!tree.takesShortcut("\r", code: 36, command: true))
        #expect(!tree.takesShortcut(" ", code: 49))
        #expect(!tree.takesShortcut("d", code: 2, command: true))
        #expect(!tree.takesShortcut("\u{7F}", code: 51, command: true))
        #expect(asked.log == ["no", "no"])
    }

    /// No test can try every key. So this holds that the view gives out two, and both to the button that cancels.
    @Test func `no key is given to the button that says yes`() throws {
        let sources = try ControlElementTests.sources()
        let view = try #require(sources.first { $0.name == "Settings/SettingsQuestionView.swift" }).text
        let ways = ["keyboardShortcut", "onKeyPress", "onExitCommand", "onCommand"]
        let keys = view.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { line in ways.contains { line.contains($0) } }
        #expect(keys == [".keyboardShortcut(.cancelAction)", ".keyboardShortcut(.defaultAction)"])
        // Each button with what is said of it, up to the next one.
        let buttons = view.components(separatedBy: "Button(").dropFirst()
        #expect(buttons.count == 3)
        for button in buttons {
            #expect(button.contains(".keyboardShortcut(") == button.hasPrefix("question.cancel, action: cancel)"))
        }
    }

    @Test(arguments: questions)
    func `each button gives its own answer`(question: SettingsQuestion) {
        let tree = tree(question)
        #expect(tree.button(question.confirm)?.press() == true)
        #expect(asked.log == ["yes"])
        #expect(tree.button(question.cancel)?.press() == true)
        #expect(asked.log == ["yes", "no"])
    }

    // MARK: How it is drawn

    @Test func `the words stand 20 from the edges, and the answers under a line at the end`() throws {
        let rects = WindowCheck.rects(of: SettingsPreviewContent.question(PrivacyAndDataSamples.deleteQuestion))
        expectRect(rects, "question", left: 0, top: 0, width: 440)
        expectRect(rects, "question.title", left: 20, top: 20, height: 20)
        // Three lines of what follows, 8 apart, each on as many lines of 18 as it takes.
        var top: CGFloat = 48
        for index in 0 ..< 3 {
            let line = try #require(rects["question.\(index)"])
            #expect(line.minX == 20 && line.minY == top && line.maxX <= 420)
            #expect(line.height >= 18 && line.height.truncatingRemainder(dividingBy: 18) == 0)
            top = line.maxY + 8
        }
        let whole = try #require(rects["question"])
        // 20 under the last line, the line above the answers, and the answers with 20 around them.
        #expect(whole.height == top - 8 + 20 + 1 + 20 + 28 + 20)
        expectRect(rects, "question.cancel", top: whole.height - 48, height: 28, right: 420)
        let confirm = try #require(rects["question.confirm"])
        #expect(confirm.maxX + 8 == rects["question.cancel"]?.minX, "the button that changes nothing is the last one")
    }

    @Test(arguments: [ColorScheme.light, .dark])
    func `the button that changes nothing is the prominent one`(scheme: ColorScheme) throws {
        let view = SettingsPreviewContent.question(PrivacyAndDataSamples.deleteQuestion)
        let rects = WindowCheck.rects(of: view, scheme: scheme)
        let pixels = try WindowCheck.pixels(of: view, scheme: scheme)
        let cancel = try #require(rects["question.cancel"])
        expectFill(pixels, at: CGPoint(x: cancel.minX + 6, y: cancel.midY), rgba(.ink, scheme), "Cancel")
        let confirm = try #require(rects["question.confirm"])
        expectFill(pixels, at: CGPoint(x: confirm.minX + 6, y: confirm.midY), rgba(.surface1, scheme), "the other")
        // What can't be taken back has the octagon and the words in `danger`, never the color alone.
        let glyph = try #require(rects["question.confirm.glyph"])
        expectFill(pixels, at: CGPoint(x: glyph.midX, y: glyph.midY), rgba(.danger, scheme), "the octagon")
    }

    // MARK: The sheet

    /// The tab with a question before everything is deleted, or with none.
    private func tab(_ question: SettingsQuestion?) -> PrivacyAndDataView {
        PrivacyAndDataView(
            PrivacyAndDataSamples.page,
            question: question,
            browsers: BrowserListSamples.list,
            heightLimit: .infinity,
            actions: PrivacyAndDataActions(
                deleting: PrivacyAndDataActions.Deleting(
                    ask: { [asked] in asked.log.append("ask") },
                    confirm: { [asked] in asked.log.append("yes") },
                    cancel: { [asked] in asked.log.append("no") }
                ),
                browsers: BrowserListActions(add: {}, remove: { _ in }, confirm: {}, cancel: {}, closed: {})
            )
        )
    }

    /// SwiftUI takes the question away when it closes the sheet itself, whatever closed it.
    @Test func `a sheet that goes with no answer is a no`() {
        let question = tab(PrivacyAndDataSamples.deleteQuestion).asked
        #expect(question.wrappedValue == PrivacyAndDataSamples.deleteQuestion)
        question.wrappedValue = PrivacyAndDataSamples.deleteQuestion
        #expect(asked.log.isEmpty, "a question that stays is no answer")
        question.wrappedValue = nil
        #expect(asked.log == ["no"])
    }

    /// The tab puts the question up while the app asks it. The sheet comes as one that keeps the app from quitting,
    /// which the app's windows undo (`SightWindow`, §17.4).
    @Test(.timeLimit(.minutes(60)))
    func `the question comes to the window as a sheet while it is asked, and not before`() async {
        let size = CGSize(width: SettingsLayout.width, height: 1000)
        let tree = AccessibilityTree(tab(nil), size: size, getsSheets: true)
        #expect(tree.sheetsKeepingTheApp.isEmpty)
        #expect(tree.button("Delete everything…")?.press() == true)
        #expect(asked.log == ["ask"])
        tree.settle()
        #expect(tree.sheetsKeepingTheApp.isEmpty, "the tab put a question up by itself")
        tree.show(tab(PrivacyAndDataSamples.deleteQuestion))
        while tree.sheetsKeepingTheApp.isEmpty, !Task.isCancelled {
            tree.settle()
            await Task.yield()
        }
        #expect(tree.sheetsKeepingTheApp == [true])
        #expect(!asked.log.contains("yes"))
    }
}
