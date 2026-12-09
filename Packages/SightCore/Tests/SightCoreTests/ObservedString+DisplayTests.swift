// SPDX-License-Identifier: Apache-2.0

import SightCore
import Testing

/// Observed text as it is shown: no control or direction characters, never empty (from the review of M1-08).
struct ObservedStringDisplayTests {
    @Test(arguments: ["Macintosh HD", "Studio-5G", "Données", "a  b", " padded ", "e\u{301}", "数据"])
    func `other text is shown unchanged`(name: String) {
        #expect(ObservedString(name).displayText == name)
    }

    @Test func `a direction override cannot make a name read as something else`() {
        // "invoice" + right-to-left override + "fdp.exe" would show as "invoiceexe.pdf".
        #expect(ObservedString("invoice\u{202E}fdp.exe").displayText == "invoicefdp.exe")
    }

    @Test(arguments: [0x061C, 0x200E, 0x200F, 0x202A, 0x202B, 0x202C, 0x202D, 0x202E, 0x2066, 0x2067, 0x2068, 0x2069])
    func `each direction control is taken out`(value: UInt32) throws {
        let scalar = try #require(Unicode.Scalar(value))
        #expect(ObservedString("a\(Character(scalar))b").displayText == "ab")
    }

    @Test(arguments: [0x00, 0x07, 0x1B, 0x1F, 0x7F, 0x80, 0x9F])
    func `each other control character is taken out`(value: UInt32) throws {
        let scalar = try #require(Unicode.Scalar(value))
        #expect(ObservedString("a\(Character(scalar))b").displayText == "ab")
    }

    @Test(arguments: [0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x85, 0x2028, 0x2029])
    func `each line break and tab becomes a space`(value: UInt32) throws {
        let scalar = try #require(Unicode.Scalar(value))
        #expect(ObservedString("a\(Character(scalar))b").displayText == "a b")
    }

    @Test func `escape sequences lose their escape, and a carriage return and line feed give two spaces`() {
        #expect(ObservedString("disk\u{1B}[31m").displayText == "disk[31m")
        #expect(ObservedString("two\r\nlines").displayText == "two  lines")
    }

    @Test func `emoji and their joiners are kept`() {
        let family = "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}"
        #expect(ObservedString("Backup \(family)").displayText == "Backup \(family)")
    }

    @Test(arguments: ["", " ", "\u{202E}", "\u{0}\u{7}", "\n\t\r", "\u{2066}\u{2069} \u{200E}"])
    func `a name with nothing left to show reads as the placeholder, never as empty`(name: String) {
        #expect(ObservedString(name).displayText == ObservedString.displayPlaceholder)
        #expect(ObservedString.displayPlaceholder == "No readable name")
    }
}
