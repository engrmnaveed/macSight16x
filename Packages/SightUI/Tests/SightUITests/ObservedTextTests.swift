// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightUI
import Testing

/// Observed names on screen: no control or direction characters (from the review of M1-08).
struct ObservedTextTests {
    @Test func `ordinary names are shown as they are`() {
        #expect(ObservedString("Macintosh HD").displayText == "Macintosh HD")
        #expect(ObservedString("Studio-5G").displayText == "Studio-5G") // copy guide §8
        #expect(ObservedString("Données").displayText == "Données")
    }

    @Test func `a direction override cannot make a name read as something else`() {
        // "invoice" + right-to-left override + "fdp.exe" would show as "invoiceexe.pdf".
        #expect(ObservedString("invoice\u{202E}fdp.exe").displayText == "invoicefdp.exe")
        let isolates = "\u{2066}a\u{2067}b\u{2068}c\u{2069}\u{200E}\u{200F}\u{061C}\u{202A}\u{202B}\u{202C}\u{202D}"
        #expect(ObservedString(isolates).displayText == "abc")
    }

    @Test func `control characters are taken out and line breaks become spaces`() {
        #expect(ObservedString("disk\u{0}\u{7}\u{1B}[31m").displayText == "disk[31m")
        #expect(ObservedString("two\nlines\r\nhere\u{2028}end").displayText == "two lines  here end")
        #expect(ObservedString("tab\there").displayText == "tab here")
        #expect(ObservedString("\u{7F}\u{9F}").displayText.isEmpty)
    }

    @Test func `emoji and their joiners are kept`() {
        let family = "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}"
        #expect(ObservedString("Backup \(family)").displayText == "Backup \(family)")
        #expect(ObservedString("e\u{301}").displayText == "e\u{301}")
    }
}
