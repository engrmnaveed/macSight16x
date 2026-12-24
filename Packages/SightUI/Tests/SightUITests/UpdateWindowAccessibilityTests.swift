// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import SwiftUI
import Testing

/// The update window as a person who uses VoiceOver or the keyboard meets it (docs/engineering/views.md §19.5), read
/// from the accessibility tree the view gives.
@Suite(.readsAccessibilityTree) @MainActor
struct UpdateWindowAccessibilityTests {
    @MainActor
    private final class Pressed {
        var log: [String] = []
    }

    private let pressed = Pressed()

    private func view(_ page: UpdateSamples.Page) -> some View {
        UpdateWindowView(page) { pressed.log.append($0) }
    }

    private func words(_ page: UpdateSamples.Page) -> [String] {
        AccessibilityTree(view(page)).elements.map(\.words)
    }

    // MARK: What is read

    @Test func `an offer is read in order, and says what the button does before it`() {
        #expect(words(UpdateSamples.offered) == [
            "AXHeading | Version 1.0.1 is available.",
            "AXStaticText | You have version 1.0.0.",
            "AXHeading | What changed",
            "AXStaticText | Release notes | Names two more agents.\nFixes the meter's fourth row.",
            "AXStaticText | Sight downloads it, then closes and opens again.",
            "AXButton | Not now",
            "AXButton | Update and reopen",
        ])
    }

    /// A note comes from the network, and may be written to sound like Sight. It is read under a name that says what it
    /// is, also where the card scrolls, and never as a line between Sight's own.
    @Test func `the notes are one element with a name of Sight's, however many there are`() throws {
        let line = "macOS needs your password to go on."
        for lines in [[line], Array(repeating: line, count: 40)] {
            let elements = AccessibilityTree(view(UpdateSamples.Page(
                headline: "Version 1.0.1 is available.", notes: UpdateSamples.notes(lines),
                explanation: "Sight downloads it, then closes and opens again.", buttons: UpdateSamples.Page.Buttons()
            ))).elements
            let notes = try #require(elements.first { $0.label == "Release notes" })
            #expect(notes.value == lines.joined(separator: "\n"))
            #expect(elements.filter { "\($0.label)\($0.value)\($0.help)".contains(line) }.count == 1)
            #expect(elements.count == 4)
        }
    }

    /// The bar says nothing of its own: the line under the headline has the amount.
    @Test func `a download is read by its amount`() {
        #expect(words(UpdateSamples.downloading) == [
            "AXHeading | Downloading version 1.0.1.",
            "AXStaticText | 3.0 MB of 12 MB",
            "AXButton | Cancel",
        ])
    }

    @Test func `a fault is read with every way on`() {
        #expect(words(UpdateSamples.notInstalled) == [
            "AXHeading | Couldn't install version 1.0.1.",
            "AXButton | Open the download page",
            "AXButton | Close",
            "AXButton | Try again",
        ])
    }

    /// What changed is a file's text from the network, so a mark in it is read and drawn as it stands.
    @Test func `nothing in the notes is read as markup`() {
        let line = "**Bold** and [a link](https://example.com)"
        let read = words(UpdateSamples.Page(
            headline: "Version 1.0.1 is available.",
            notes: UpdateSamples.notes([line]),
            buttons: UpdateSamples.Page.Buttons()
        ))
        #expect(read.last == "AXStaticText | Release notes | \(line)")
    }

    // MARK: When what it says changes

    /// A check takes the button that was pressed away with its answer, and nothing else would say what came of it.
    @Test func `another headline is another heading, and leaves nothing of the one before`() {
        let tree = AccessibilityTree(view(UpdateSamples.checking))
        tree.show(view(UpdateSamples.nothingNewer))
        #expect(tree.elements.map(\.words) == [
            "AXHeading | No newer version was found.",
            "AXStaticText | Version 1.0.0. Last checked today at 10:02.",
            "AXButton | Close",
        ])
    }

    /// Where there is a focus to give, as in a window, every headline can be given it (views.md §5.1).
    @Test(arguments: UpdateSamples.all.map(\.name))
    func `the headline can be given VoiceOver's focus`(name: String) throws {
        let page = try #require(UpdateSamples.all.first { $0.name == name }?.page)
        let view = UpdatePreviewContent.window(page)
        #expect(WindowCheck.rects(of: view.environment(\.givesReadingFocus, true))["readingFocus"] != nil)
        #expect(WindowCheck.rects(of: view)["readingFocus"] == nil)
    }

    // MARK: The buttons and the keyboard

    /// An offer that came a moment ago: Return waits, since the person may have pressed it for "Try again". Escape
    /// doesn't. A press of the button itself is told to the app, whose model decides.
    @Test func `on an offer Return does nothing until it is armed, and Escape leaves it at once`() throws {
        func offer(isArmed: Bool) -> UpdateSamples.Page {
            let buttons = UpdateSamples.offered.buttons
            return UpdateSamples.Page(
                headline: UpdateSamples.offered.headline, notes: UpdateSamples.offered.notes,
                buttons: UpdateSamples.Page.Buttons(
                    main: buttons.main, isMainArmed: isArmed, closing: buttons.closing
                )
            )
        }
        let tree = AccessibilityTree(view(offer(isArmed: false)))
        #expect(!tree.takesShortcut("\r", code: 36))
        #expect(pressed.log.isEmpty)
        #expect(tree.takesShortcut("\u{1B}", code: 53))
        #expect(try #require(tree.button("Update and reopen")).press())
        #expect(pressed.log == ["Not now", "Update and reopen"])
        let elements = tree.elements.map(\.words)
        tree.show(view(offer(isArmed: true)))
        #expect(tree.takesShortcut("\r", code: 36))
        #expect(pressed.log.last == "Update and reopen" && pressed.log.count == 3)
        #expect(tree.elements.map(\.words) == elements)
    }

    @Test(arguments: UpdateSamples.all.map(\.name))
    func `each button does its own thing, Return the main one's and Escape the closing one's`(name: String) throws {
        let page = try #require(UpdateSamples.all.first { $0.name == name }?.page)
        let tree = AccessibilityTree(view(page))
        let buttons = page.buttons
        for button in [buttons.main, buttons.closing].compactMap(\.self) + buttons.others {
            #expect(try #require(tree.button(button.title)).press())
            #expect(pressed.log == [button.action])
            pressed.log = []
        }
        #expect(tree.takesShortcut("\r", code: 36) == (buttons.main != nil))
        #expect(pressed.log == [buttons.main?.action].compactMap(\.self))
        pressed.log = []
        #expect(tree.takesShortcut("\u{1B}", code: 53) == (buttons.closing != nil))
        #expect(pressed.log == [buttons.closing?.action].compactMap(\.self))
    }
}
