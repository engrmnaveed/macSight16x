// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import SwiftUI
import Testing

/// The rows of the Agents list that open and close in place, as VoiceOver has them (views.md §14.4): the Apps row and a
/// group's header in the crowded form are buttons it can press, and a row with nothing to open is no button.
@MainActor
struct AgentsDisclosureTests {
    /// Counts the presses that reached a row.
    final class Presses {
        var count = 0
    }

    /// Presses every button VoiceOver finds in a view's body once, and says how many there were.
    private static func press(_ body: Any) -> Int {
        let actions = PressableButtons.actions(in: body)
        actions.forEach { $0() }
        return actions.count
    }

    @Test(arguments: [false, true])
    func `the Apps row is a button VoiceOver can press, open or closed`(isOpen: Bool) {
        let presses = Presses()
        let row = AgentsDisclosureRow(group: AgentsSamples.apps, place: 0, isOpen: isOpen) { presses.count += 1 }
        #expect(AgentsSamples.apps.isExpandable)
        #expect(Self.press(row.body) == 1, "one button")
        #expect(presses.count == 1, "its press opens or closes the row")
    }

    @Test func `a row with nothing to open is no button`() {
        let row = AgentsDisclosureRow(group: AgentsSamples.system, place: 1, isOpen: false) {}
        #expect(!AgentsSamples.system.isExpandable)
        #expect(!AgentsCommandsTests.containsButton(row.body))
    }

    @Test(arguments: [0, 1], [false, true])
    func `a crowd group's header is a button VoiceOver can press, open or closed`(place: Int, isOpen: Bool) {
        let presses = Presses()
        let group = AgentsCrowd.Group(title: "Working", count: "6 of 9", rows: [AgentsSamples.claudeCode])
        let header = AgentsCrowdHeader(group: group, place: place, isOpen: isOpen) { presses.count += 1 }
        #expect(Self.press(header.body) == 1, "one button")
        #expect(presses.count == 1, "its press opens or closes the group")
    }

    // MARK: The way the tests above look

    /// What puts another element in a button's place takes its press too, wherever it stands; what only names it does
    /// not.
    @Test func `a button whose element is replaced cannot be pressed, and one that is only named can`() {
        let presses = Presses()
        let button = Button { presses.count += 1 } label: { Text(verbatim: "Apps") }
        #expect(PressableButtons.actions(in: button.accessibilityElement(children: .ignore)).isEmpty)
        #expect(PressableButtons.actions(in: button.accessibilityElement()).isEmpty)
        #expect(PressableButtons.actions(in: button.accessibilityElement(children: .combine)).isEmpty)
        #expect(PressableButtons.actions(in: button.accessibilityRepresentation { Text(verbatim: "Apps") }).isEmpty)
        #expect(PressableButtons.actions(in: VStack { button }.accessibilityElement(children: .ignore)).isEmpty)
        #expect(PressableButtons.actions(in: VStack { button }.accessibilityElement(children: .contain)).count == 1)
        let named = button.buttonStyle(.plain).spoken(SpokenElement(label: "Apps", value: "Collapsed"))
        #expect(Self.press(named.accessibilityAddTraits(.isHeader)) == 1)
        #expect(presses.count == 1)
    }
}
