// SPDX-License-Identifier: Apache-2.0

@testable import SightUI
import SwiftUI
import Testing

/// What the card by program hands to VoiceOver (views.md §15.9), read from the accessibility tree the view gives.
/// `NetworkProgramSpokenTests` holds the words, and this that the view says them, of each row as it stands.
@Suite(.readsAccessibilityTree) @MainActor
struct NetworkProgramElementTests {
    private static func tree(_ view: some View) -> AccessibilityTree {
        AccessibilityTree(view, size: CGSize(width: 924, height: 600))
    }

    /// What the elements of a tree say, name and state, in the order they are read. The stack that holds the lines of
    /// an open row is an element with nothing to say.
    private static func said(_ tree: AccessibilityTree) -> [String] {
        tree.elements.filter { !$0.label.isEmpty }
            .map { $0.value.isEmpty ? $0.label : "\($0.label) (\($0.value))" }
    }

    private static func row(_ row: NetworkProgramRow, isOpen: Bool) -> NetworkProgramRowView {
        NetworkProgramRowView(row: row, place: 0, isOpen: isOpen) {}
    }

    /// Four addresses, so that two are read only once the row is open, one of them of a private network.
    private static let codex = NetworkProgramRow(
        id: NetworkRow.Identity("codex"), actor: .agent, name: NetworkSamples.named("Codex"), title: "4 addresses",
        lines: [
            ("198.51.100.21", nil), ("192.0.2.13", nil), ("192.168.1.20", "On a private network"), ("192.0.2.11", nil),
        ].map { .init(text: NetworkSamples.cell($0, style: .data), content: .address, network: $1) },
        linesWhenClosed: 2, moreWhenClosed: "2 more addresses", lastSeen: "Now"
    )

    @Test func `a closed row is one button that says it is closed and how many more there are`() {
        let tree = Self.tree(Self.row(Self.codex, isOpen: false))
        #expect(tree.elements.count == 1 && tree.buttons.count == 1)
        #expect(Self.said(tree) == [
            "Codex, Address 4 addresses, 198.51.100.21, 192.0.2.13, 2 more addresses, Last seen Now (Collapsed)",
        ])
    }

    @Test func `an open row says it is open, and not how many more there are`() throws {
        let tree = Self.tree(Self.row(Self.codex, isOpen: true))
        let button = try #require(tree.buttons.count == 1 ? tree.buttons.first : nil)
        #expect(button.label == "Codex, Address 4 addresses, 198.51.100.21, 192.0.2.13, Last seen Now")
        #expect(button.value == "Expanded")
    }

    /// The addresses a row opened are read one by one after it, each with what it says of itself.
    @Test func `an address that a row opened is read with what it says of itself`() {
        let said = Self.said(Self.tree(Self.row(Self.codex, isOpen: true)))
        #expect(Array(said.dropFirst()) == ["192.168.1.20, On a private network", "192.0.2.11"])
    }

    /// Its title alone would leave out who connected, and what the view draws would read programs out as addresses.
    @Test func `this Mac's row is one element that says the whole sentence`() throws {
        let row = try #require(NetworkSamples.crowded.thisMac)
        #expect(Self.said(Self.tree(NetworkThisMacRowView(row: row, hasRuleAbove: true))) == [
            "This Mac only. Claude Code, Mail, and 3 more connected to a program on this Mac. Last seen Now.",
        ])
    }
}
