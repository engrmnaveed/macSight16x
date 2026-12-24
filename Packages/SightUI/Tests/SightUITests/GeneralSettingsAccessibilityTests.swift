// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import SwiftUI
import Testing

/// The General tab as a person who uses VoiceOver or the keyboard meets it (docs/engineering/views.md §17.5), read
/// from the accessibility tree the view gives, with the system's switch in it as a window has it.
@Suite(.readsAccessibilityTree) @MainActor
struct GeneralSettingsAccessibilityTests {
    /// What the controls asked for, in order.
    @MainActor
    private final class Asked {
        var log: [String] = []
        var appearance = AppearanceChoice.system
    }

    private let asked = Asked()

    private func tab(
        _ row: LoginItemRow = SettingsPreviewContent.loginItem(.caption),
        notices: Notices? = SettingsPreviewContent.notices
    ) -> some View {
        GeneralSettingsView(
            loginItem: row,
            appearance: Binding(get: { asked.appearance }, set: { asked.appearance = $0 }),
            notices: notices,
            actions: GeneralSettingsActions(
                setLoginItem: { [asked] in asked.log.append("login \($0)") },
                openLoginItems: { [asked] in asked.log.append("open") }
            )
        )
        .environment(\.drawsSystemControls, true)
    }

    private func tree(
        _ row: LoginItemRow = SettingsPreviewContent.loginItem(.caption),
        appearance: AppearanceChoice = .system,
        notices: Notices? = SettingsPreviewContent.notices
    ) -> AccessibilityTree {
        asked.appearance = appearance
        return AccessibilityTree(tab(row, notices: notices), size: CGSize(width: SettingsLayout.width, height: 600))
    }

    // MARK: What is read

    @Test func `the tab is read in order, each row's words before its controls`() {
        #expect(tree().elements.map(\.words) == [
            "AXHeading | Startup",
            "AXStaticText | Open 16x Sight at login | It starts in the menu bar. No window opens.",
            "AXCheckBox | Open 16x Sight at login",
            "AXHeading | Appearance",
            "AXGroup | Appearance",
            "AXButton | Match system",
            "AXButton | Light",
            "AXButton | Dark",
            "AXHeading | About",
            "AXStaticText | 16x Sight is free and open source (Apache-2.0). | No account, no telemetry, no paid tier.",
            "AXLink | View source",
            "AXStaticText | Licenses | Sight's own, and those of the software and data in it.",
            "AXButton | View licenses",
        ])
    }

    @Test func `a build without the notices has no row for them`() {
        let words = tree(notices: nil).elements.map(\.words)
        #expect(words.last == "AXLink | View source")
    }

    /// The button to System Settings stands with the lines that need it, before the switch, and with no other.
    @Test(arguments: LoginItemRow.Line.allCases)
    func `the way to System Settings is there when macOS stands in the way`(line: LoginItemRow.Line) {
        let row = SettingsPreviewContent.loginItem(line)
        let words = tree(row).elements.map(\.words)
        #expect(words[1] == "AXStaticText | Open 16x Sight at login | \(SettingsText.loginItem(line))")
        #expect((words[2] == "AXButton | Open Login Items") == row.offersLoginItems)
        #expect(words[row.offersLoginItems ? 3 : 2] == "AXCheckBox | Open 16x Sight at login")
    }

    /// The Tab key leads to the switch alone, past the row's words, so the switch says the line as well.
    @Test(arguments: LoginItemRow.Line.allCases)
    func `the switch says the row's line after its name`(line: LoginItemRow.Line) throws {
        let elements = tree(SettingsPreviewContent.loginItem(line)).elements
        let control = try #require(elements.first { $0.role == "AXCheckBox" })
        #expect(control.help == SettingsText.loginItem(line))
    }

    // MARK: What is pressed

    @Test func `the switch asks for the other state and keeps showing what it was told`() throws {
        for isOn in [false, true] {
            let tree = tree(LoginItemRow(isOn: isOn, canChange: true, line: .caption))
            let control = try #require(tree.elements.first { $0.role == "AXCheckBox" })
            #expect(control.isEnabled && control.isOn == isOn)
            control.press()
            #expect(tree.elements.first { $0.role == "AXCheckBox" }?.isOn == isOn)
        }
        #expect(asked.log == ["login true", "login false"])
    }

    /// The rows of one change, as the model gives them (§17.2). A second press while macOS works asks again, which the
    /// model leaves out, and the switch must not stand elsewhere than the row says.
    @Test func `through a change the switch keeps the keyboard and stands where the row says`() {
        let tree = tree()
        tree.focusSwitch()
        #expect(tree.switchHasFocus && tree.switchIsOn == false)
        tree.useSwitch()
        tree.show(tab(LoginItemRow(isOn: true, canChange: true, line: .caption)))
        #expect(tree.switchHasFocus && tree.switchIsOn == true)
        tree.useSwitch()
        #expect(tree.switchHasFocus && tree.switchIsOn == true)
        tree.show(tab(SettingsPreviewContent.loginItem(.notAdded)))
        #expect(tree.switchHasFocus && tree.switchIsOn == false)
        #expect(asked.log == ["login true", "login false"])
    }

    @Test func `a switch that cannot be used does nothing`() throws {
        let tree = tree(SettingsPreviewContent.loginItem(.demoMode))
        let control = try #require(tree.elements.first { $0.role == "AXCheckBox" })
        #expect(!control.isEnabled)
        control.press()
        #expect(asked.log.isEmpty)
    }

    @Test func `the button opens System Settings`() {
        #expect(tree(SettingsPreviewContent.loginItem(.notAdded)).button("Open Login Items")?.press() == true)
        #expect(asked.log == ["open"])
    }

    @Test(arguments: AppearanceChoice.allCases)
    func `each segment chooses its appearance`(choice: AppearanceChoice) {
        let other: AppearanceChoice = choice == .system ? .dark : .system
        #expect(tree(appearance: other).button(SettingsText.appearance(choice))?.press() == true)
        #expect(asked.appearance == choice)
    }

    // MARK: The notices

    @Test func `the notices close with Done and with Escape, and not with Return`() throws {
        let notices = try #require(SettingsPreviewContent.notices)
        let sheet = AccessibilityTree(NoticesView(notices) { [asked] in asked.log.append("done") })
        #expect(sheet.elements.first?.words == "AXHeading | Licenses")
        #expect(sheet.button("Done")?.press() == true)
        #expect(sheet.takesShortcut("\u{1B}", code: 53))
        #expect(!sheet.takesShortcut("\r", code: 36))
        #expect(asked.log == ["done", "done"])
    }

    /// The key goes on to the window, which does nothing with it (§17.4).
    @Test func `the tab itself leaves Escape alone`() {
        #expect(!tree().takesShortcut("\u{1B}", code: 53))
    }

    @Test func `the notices are read whole, one text after the other`() throws {
        let texts = try AccessibilityTree(NoticesText(notices: #require(SettingsPreviewContent.notices))).elements
        #expect(texts.map(\.words).contains { $0.contains("The text of NOTICE.") })
        #expect(texts.map(\.words).contains { $0.contains("The text of LICENSE.") })
    }
}
