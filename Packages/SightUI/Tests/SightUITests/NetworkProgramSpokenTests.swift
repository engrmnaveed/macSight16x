// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import SwiftUI
import Testing

/// What VoiceOver reads of the card by program (views.md §15.9), and what it can press there.
@MainActor
struct NetworkProgramSpokenTests {
    private static let rows = NetworkSamples.programs.rows

    // MARK: Words

    @Test func `a program's row reads its name, its addresses and when it was last seen`() {
        #expect(NetworkSpoken.program(Self.rows[0], isOpen: false) == SpokenElement(
            label: "Claude Code, Address 15 addresses, 198.51.100.10, 198.51.100.21, 13 more addresses, Last seen Now",
            value: "Collapsed"
        ))
        #expect(NetworkSpoken.program(Self.rows[3], isOpen: false) == SpokenElement(
            label: "aider, Address 198.51.100.10, Last seen 8:38\u{202F}AM"
        ))
        #expect(NetworkSpoken.program(Self.rows[4], isOpen: false) == SpokenElement(
            label: "Cursor, Agent inside, Address 198.51.100.21, "
                + "This may include what Cursor's own agent connected to., Last seen 9:58\u{202F}AM"
        ))
        #expect(NetworkSpoken.program(Self.rows[9], isOpen: false) == SpokenElement(
            label: "Safari, Address Not kept, Sight doesn't keep what browsers are connected to., "
                + "Last seen 9:30\u{202F}AM"
        ))
    }

    /// How many more there are is said under an open row, after the addresses it opened, and not in the row too.
    @Test func `an open row leaves what follows its addresses to the lines under it`() {
        #expect(NetworkSpoken.program(Self.rows[0], isOpen: true) == SpokenElement(
            label: "Claude Code, Address 15 addresses, 198.51.100.10, 198.51.100.21, Last seen Now", value: "Expanded"
        ))
    }

    @Test func `what an address says of itself is read after it`() {
        let row = NetworkSamples.onPrivateNetwork
        #expect(row.lines.map(NetworkSpoken.place) == [
            "192.168.1.20, On a private network", "fd12:3456:789a:1c2a:33ff:fe44:5566:7788, On a private network",
            "198.51.100.11",
        ])
        #expect(NetworkSpoken.program(row, isOpen: false).label == "Mail, Address At least 3 addresses, "
            + row.lines.map(NetworkSpoken.place).joined(separator: ", ") + ", Last seen Now")
    }

    /// Its names stand in the column of addresses, so it is read in sentences and that column's title is not.
    @Test func `this Mac's row reads as a sentence, and its programs never as an address`() throws {
        let row = try #require(NetworkSamples.programs.thisMac)
        #expect(NetworkSpoken.thisMac(row) == SpokenElement(
            label: "This Mac only. Connected to a program on this Mac: Claude Code. Last seen 9:58\u{202F}AM."
        ))
        #expect(try NetworkSpoken.thisMac(#require(NetworkSamples.crowded.thisMac)) == SpokenElement(
            label: "This Mac only. Connected to a program on this Mac: Claude Code, Mail, and 3 more. Last seen Now."
        ))
    }

    @Test func `the card and its titles are named`() {
        #expect(NetworkText.programs == "Connections by app and agent")
        #expect(NetworkText.columnAddress == "Address")
        #expect(NetworkText.columnLastSeen == "Last seen")
    }

    // MARK: Pressing

    @Test(arguments: [false, true])
    func `a row with more to show is a button VoiceOver can press, open or closed`(isOpen: Bool) {
        let presses = AgentsDisclosureTests.Presses()
        let view = NetworkProgramRowView(row: Self.rows[0], place: 0, isOpen: isOpen) { presses.count += 1 }
        let actions = PressableButtons.actions(in: view.body)
        #expect(Self.rows[0].isExpandable && actions.count == 1, "one button")
        actions.forEach { $0() }
        #expect(presses.count == 1, "its press opens or closes the row")
    }

    /// One that shows everything, or keeps nothing, would open to nothing.
    @Test(arguments: [4, 5, 6, 9])
    func `a row that shows everything is no button`(place: Int) {
        let view = NetworkProgramRowView(row: Self.rows[place], place: place, isOpen: false) {}
        #expect(!Self.rows[place].isExpandable)
        #expect(!AgentsCommandsTests.containsButton(view.body))
    }
}
