// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import ProbeKit
import Testing

struct EscapingTests {
    /// Characters that must never reach a terminal or a log raw, with what each could do.
    private static let dangerous: [(name: String, scalar: UInt32)] = [
        ("NUL", 0x00), ("bell", 0x07), ("backspace", 0x08), ("tab", 0x09), ("line feed", 0x0A),
        ("carriage return", 0x0D), ("escape, which starts a terminal sequence", 0x1B), ("delete", 0x7F),
        ("next line", 0x85), ("C1 control sequence introducer", 0x9B), ("soft hyphen", 0xAD),
        ("no-break space", 0xA0), ("Arabic letter mark", 0x61C), ("Hangul filler", 0x3164),
        ("zero-width space", 0x200B), ("zero-width non-joiner", 0x200C), ("zero-width joiner", 0x200D),
        ("left-to-right mark", 0x200E), ("right-to-left mark", 0x200F), ("line separator", 0x2028),
        ("paragraph separator", 0x2029), ("left-to-right embedding", 0x202A), ("right-to-left embedding", 0x202B),
        ("pop directional formatting", 0x202C), ("left-to-right override", 0x202D),
        ("right-to-left override", 0x202E), ("narrow no-break space", 0x202F), ("word joiner", 0x2060),
        ("left-to-right isolate", 0x2066), ("right-to-left isolate", 0x2067), ("first strong isolate", 0x2068),
        ("pop directional isolate", 0x2069), ("ideographic space", 0x3000), ("blank Braille pattern", 0x2800),
        ("variation selector", 0xFE0F), ("byte order mark", 0xFEFF), ("interlinear annotation", 0xFFF9),
        ("tag begin", 0xE0001), ("tag letter", 0xE0041), ("private use", 0xE000), ("noncharacter", 0xFFFF),
    ]

    @Test(arguments: dangerous)
    func `plain text escapes it`(name: String, value: UInt32) throws {
        let scalar = try #require(Unicode.Scalar(value), "\(name)")
        let escaped = Escaping.plain("a" + String(scalar) + "b")
        #expect(escaped == "a\\u{\(String(value, radix: 16, uppercase: true))}b", "\(name)")
        #expect(!escaped.unicodeScalars.contains(where: Escaping.needsEscape), "\(name)")
    }

    @Test(arguments: dangerous)
    func `json escapes it and reads back as the same text`(name: String, value: UInt32) throws {
        let scalar = try #require(Unicode.Scalar(value), "\(name)")
        let original = "a" + String(scalar) + "b"
        let json = Escaping.json(original)
        #expect(!json.unicodeScalars.contains(where: Escaping.needsEscape), "\(name)")
        let decoded = try JSONSerialization.jsonObject(with: Data(json.utf8), options: [.fragmentsAllowed])
        #expect(decoded as? String == original, "\(name)")
    }

    @Test func `no character that needs it survives in either form`() {
        // Every Unicode scalar, so that a character outside the table above cannot slip by.
        var survivors: [UInt32] = []
        for value in UInt32(0) ... 0x10FFFF {
            guard let scalar = Unicode.Scalar(value) else {
                continue
            }
            let text = "x" + String(scalar) + "y"
            let raw = Escaping.plain(text).unicodeScalars.contains(where: Escaping.needsEscape)
                || Escaping.json(text).unicodeScalars.contains(where: Escaping.needsEscape)
            if raw {
                survivors.append(value)
            }
        }
        #expect(survivors.isEmpty)
    }

    @Test func `ordinary text is kept as it is`() {
        for text in ["/opt/example/bin/agent", "café", "日本語のパス", "launch 🚀", "a b", "com.example.agent-1_x"] {
            #expect(Escaping.plain(text) == text)
            #expect(Escaping.json(text) == "\"" + text + "\"")
        }
    }

    @Test func `a backslash is doubled in plain text so that an escape cannot be forged`() {
        #expect(Escaping.plain("a\\u{1B}b") == "a\\\\u{1B}b")
        #expect(Escaping.plain("a\u{1B}b") == "a\\u{1B}b")
    }

    @Test func `a quote and a backslash are escaped in json`() throws {
        let original = "say \"hi\" \\ done"
        let json = Escaping.json(original)
        #expect(json == "\"say \\\"hi\\\" \\\\ done\"")
        #expect(try JSONSerialization
            .jsonObject(with: Data(json.utf8), options: [.fragmentsAllowed]) as? String == original)
    }

    @Test func `a character outside the basic plane is escaped as a pair in json`() throws {
        let json = Escaping.json("\u{E0041}")
        #expect(json == "\"\\uDB40\\uDC41\"")
        #expect(try JSONSerialization
            .jsonObject(with: Data(json.utf8), options: [.fragmentsAllowed]) as? String == "\u{E0041}")
    }

    @Test func `a name made to read as another cannot hide its direction override`() {
        let forged = "report\u{202E}fdp.exe"
        let escaped = Escaping.plain(forged)
        #expect(escaped == "report\\u{202E}fdp.exe")
    }

    @Test func `a line break cannot start a forged line`() {
        let forged = "/opt/example/bin/agent\n    signing identifier:    com.example.apple"
        #expect(!Escaping.plain(forged).contains("\n"))
        #expect(!Escaping.json(forged).contains("\n"))
    }
}
