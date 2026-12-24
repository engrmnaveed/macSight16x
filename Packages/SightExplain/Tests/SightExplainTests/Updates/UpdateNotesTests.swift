// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightExplain
import Testing

/// What changed in a release: plain text from the network, shown line by line and never as anything but text.
struct UpdateNotesTests {
    private func lines(_ text: String) -> [String] {
        UpdateNotes(ObservedString(text)).lines
    }

    @Test func `each line of the text is a line`() {
        #expect(lines("Names two more agents.\nMends a gap in the day's chart.") == [
            "Names two more agents.", "Mends a gap in the day's chart.",
        ])
    }

    @Test func `every kind of line break ends a line, and empty lines are left out`() {
        #expect(lines("a\r\nb\rc\u{2028}d\u{2029}e\u{85}f\n\n  \n\u{200B}\ng") == ["a", "b", "c", "d", "e", "f", "g"])
    }

    @Test func `spaces around a line go and the ones inside stay`() {
        #expect(lines("  - Names  two agents. \t") == ["- Names  two agents."])
    }

    /// Markup is text: nothing here reads it.
    @Test func `markup shows as it is written`() {
        let text = "<b>New</b> [link](https://example.com) **bold** &amp;"
        #expect(lines(text) == [text])
    }

    @Test func `characters that turn or hide text are taken out`() {
        #expect(lines("\u{202E}Mends\u{2066} a\u{200B} gap\u{0}.") == ["Mends a gap."])
    }

    @Test func `no readable text gives no line`() {
        #expect(lines("").isEmpty)
        #expect(lines(" \n\u{200B}\u{2800}\n").isEmpty)
    }

    // MARK: - Length

    @Test func `the longest list shown is forty lines, and a longer one ends in an ellipsis`() {
        let forty = (1 ... 40).map { "Line \($0)" }
        #expect(lines(forty.joined(separator: "\n")) == forty)
        #expect(lines((forty + ["Line 41"]).joined(separator: "\n")) == forty + ["…"])
    }

    @Test func `a text that was cut on its way here ends in an ellipsis`() {
        let long = String(repeating: "a", count: ObservedString.byteLimit + 1)
        #expect(lines(long) == [String(repeating: "a", count: ObservedString.byteLimit), "…"])
    }
}
