// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import SwiftUI
import Testing

/// The first run as a person who uses VoiceOver or the keyboard meets it (views.md §18), read from the accessibility
/// tree the view gives: every word is read once and in order, the step with the title, and both buttons can be pressed.
@Suite(.readsAccessibilityTree) @MainActor
struct FirstRunAccessibilityTests {
    /// What the buttons did, in order.
    @MainActor
    private final class Pressed {
        var log: [String] = []

        var actions: FirstRunActions {
            FirstRunActions(forward: { self.log.append("forward") }, back: { self.log.append("back") })
        }
    }

    private let pressed = Pressed()

    /// A screen whose choices are one button, since Settings' rows are held by their own tests.
    private func view(_ page: FirstRunPage, vitals: GlanceVitalsModel? = GlanceSamples.calm) -> some View {
        FirstRunView(page, vitals: vitals, actions: pressed.actions) {
            Button("A choice") { pressed.log.append("choice") }
        }
    }

    private func tree(_ page: FirstRunPage, vitals: GlanceVitalsModel? = GlanceSamples.calm) -> AccessibilityTree {
        AccessibilityTree(view(page, vitals: vitals), size: FirstRunLayout.size)
    }

    // MARK: What is read

    @Test func `the first screen is read in order`() {
        #expect(tree(FirstRunSamples.welcome).elements.map(\.words) == [
            "AXStaticText | 16x Sight",
            "AXHeading | See what your Mac is doing, and who's doing it. | Step 1 of 4",
            "AXStaticText | Sight shows your Mac's vitals, and where your apps and agents connect.",
            "AXStaticText | Free and open source. Nothing Sight sees leaves this Mac.",
            "AXStaticText | Sight keeps a record of what it sees on this Mac. "
                + "You can delete it in Settings, under Privacy and data.",
            "AXButton | Start",
        ])
    }

    /// The vitals are read as Glance reads them, and are no buttons.
    @Test func `the second screen reads the vitals after its words`() {
        #expect(tree(FirstRunSamples.vitals).elements.map(\.words) == [
            "AXHeading | Vitals are live. | Step 2 of 4",
            "AXStaticText | This already works. No permission needed.",
            "AXStaticText | Click the meter in the menu bar to open it.",
            "AXUnknown | CPU | 23%, steady",
            "AXUnknown | Memory | 61%, steady",
            "AXUnknown | Network | Received, 4.2 megabytes per second, rising. "
                + "Sent, 310 kilobytes per second, steady.",
            "AXUnknown | Battery | 78%, steady",
            "AXButton | Back",
            "AXButton | Continue",
        ])
    }

    @Test func `the third screen reads what Sight doesn't show under a heading`() {
        #expect(tree(FirstRunSamples.connections).elements.map(\.words) == [
            "AXHeading | See where your apps and agents connect. | Step 3 of 4",
            "AXStaticText | Every few seconds, Sight looks at the programs you run and the addresses they're connected "
                + "to. It only looks: it can't stop a connection.",
            "AXHeading | What it doesn't show",
            "AXStaticText | The names behind the addresses.",
            "AXStaticText | How much each app sends or receives.",
            "AXStaticText | Every program and connection: one that comes and goes between two looks can be missed.",
            "AXStaticText | What runs under other accounts, the system's own included.",
            "AXStaticText | Which permissions your apps have.",
            "AXButton | Back",
            "AXButton | Continue",
        ])
    }

    @Test func `the last screen reads the meter's rows as one, then the choices`() {
        #expect(tree(FirstRunSamples.menuBar(notice: FirstRunSamples.demoMode)).elements.map(\.words) == [
            "AXHeading | Sight lives here. | Step 4 of 4",
            "AXStaticText | Click the meter in the menu bar any time to see who is doing what.",
            "AXStaticText | The meter's rows, from the top | CPU, Memory, Network, Your agents",
            "AXButton | A choice",
            "AXStaticText | Demo mode: sample data and planned features",
            "AXButton | Back",
            "AXButton | Done",
        ])
    }

    @Test func `from a disk image the line is read where the choices were`() {
        let page = FirstRunSamples.menuBar(insteadOfChoices: FirstRunSamples.moveToApplications)
        let words = tree(page).elements.map(\.words)
        #expect(words.contains("AXStaticText | \(FirstRunSamples.moveToApplications)"))
        #expect(!words.contains("AXButton | A choice"))
    }

    // MARK: The choices

    private func choices(_ login: LoginItemRow, updates: UpdateSettings.Switch?) -> AccessibilityTree {
        let view = FirstRunChoices(loginItem: login, updates: updates, actions: FirstRunChoiceActions(
            setLoginItem: { [pressed] in pressed.log.append("login \($0)") },
            openLoginItems: { [pressed] in pressed.log.append("open") },
            setAutomaticUpdates: { [pressed] in pressed.log.append("updates \($0)") }
        ))
        return AccessibilityTree(view.environment(\.drawsSystemControls, true), size: FirstRunLayout.size)
    }

    /// Each row as Settings reads it, and each switch with its row's line, since the Tab key leads to it alone.
    @Test func `each choice is read before its switch, which says its line`() {
        let tree = choices(SettingsPreviewContent.loginItem(.caption), updates: UpdateSamples.settings.automatic)
        let sentence = "Once a day. A check says which version of Sight you have, and nothing else about this Mac. "
            + "The server also sees your internet address, as any server does."
        #expect(tree.elements.map(\.words) == [
            "AXStaticText | Open 16x Sight at login | It starts in the menu bar. No window opens.",
            "AXCheckBox | Open 16x Sight at login",
            "AXStaticText | Check for updates automatically | \(sentence)",
            "AXCheckBox | Check for updates automatically",
        ])
        let switches = tree.elements.filter { $0.role == "AXCheckBox" }
        #expect(switches.map(\.help) == [SettingsText.loginItem(.caption), sentence])
        #expect(switches.map(\.isOn) == [false, true] && switches.allSatisfy(\.isEnabled))
        for control in switches {
            control.press()
        }
        #expect(pressed.log == ["login true", "updates false"])
    }

    @Test func `in demo mode neither can be used`() {
        let tree = choices(
            SettingsPreviewContent.loginItem(.demoMode), updates: UpdateSamples.settingsInDemoMode.automatic
        )
        let switches = tree.elements.filter { $0.role == "AXCheckBox" }
        #expect(switches.count == 2 && !switches.contains(where: \.isEnabled))
        for control in switches {
            control.press()
        }
        #expect(pressed.log.isEmpty)
    }

    @Test func `a copy with no updates has the one choice, and the way to System Settings where it helps`() {
        let tree = choices(SettingsPreviewContent.loginItem(.offInSystemSettings), updates: nil)
        #expect(tree.elements.map(\.role) == ["AXStaticText", "AXButton", "AXCheckBox"])
        #expect(tree.button("Open Login Items")?.press() == true)
        #expect(pressed.log == ["open"])
    }

    // MARK: The buttons and the keyboard

    @Test(arguments: FirstRunPage.Kind.allCases)
    func `each button of a screen does its own thing, and so does Return`(kind: FirstRunPage.Kind) throws {
        let page = FirstRunSamples.page(kind)
        let tree = tree(page)
        #expect(try #require(tree.button(page.buttons.forward)).press())
        #expect(pressed.log == ["forward"])
        if let back = page.buttons.back {
            #expect(try #require(tree.button(back)).press())
            #expect(pressed.log == ["forward", "back"])
        }
        pressed.log = []
        #expect(tree.takesShortcut("\r", code: 36))
        #expect(pressed.log == ["forward"])
    }

    /// Escape closes no window here, so it does nothing: a person would lose the screens after it.
    @Test func `no other key does anything`() {
        let tree = tree(FirstRunSamples.connections)
        #expect(!tree.takesShortcut("\u{1B}", code: 53))
        #expect(!tree.takesShortcut(" ", code: 49))
        #expect(pressed.log.isEmpty)
    }

    /// The next screen comes in the same window, by the same view: what is read is the new screen's alone.
    @Test func `going on leaves nothing of the screen before`() {
        let tree = tree(FirstRunSamples.welcome)
        tree.show(view(FirstRunSamples.connections).frame(width: 680, height: 480))
        let words = tree.elements.map(\.words)
        #expect(words.first == "AXHeading | See where your apps and agents connect. | Step 3 of 4")
        #expect(!words.contains("AXStaticText | 16x Sight") && !words.contains("AXButton | Start"))
    }

    /// Where there is a focus to give, as in a window, each screen's title can be given it (views.md §5.1).
    @Test(arguments: FirstRunPage.Kind.allCases)
    func `the title of each screen can be given VoiceOver's focus`(kind: FirstRunPage.Kind) {
        let view = FirstRunPreviewContent.screen(FirstRunSamples.page(kind))
        let given = WindowCheck.rects(of: FirstRunFocus { view })
        // The second screen's tiles can take it too, and say so under the same name.
        #expect(given["readingFocus"] != nil)
        #expect(WindowCheck.rects(of: view)["readingFocus"] == nil)
    }
}

/// A view that can be given VoiceOver's focus, as in a window, though it is drawn into an image.
private struct FirstRunFocus<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content.environment(\.givesReadingFocus, true)
    }
}
