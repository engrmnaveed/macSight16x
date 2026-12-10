// SPDX-License-Identifier: Apache-2.0

@testable import SightActorsCore
import SightCore
import Testing

/// The matcher has two guards against look-alike text, each enough on its own: observed text must be whole ASCII,
/// and lookups compare bytes. The matcher's tests pass while either one holds, so each is tested here alone.
@Suite("Byte-for-byte text")
struct ExactTextTests {
    @Test(arguments: [
        ("EXAMPLET\u{212A}1", "EXAMPLETK1"),
        ("com.example.\u{212A}it", "com.example.Kit"),
        ("cafe\u{301}", "caf\u{E9}"),
        ("a\u{37E}", "a;"),
    ])
    func `text equal only as Unicode is two keys`(_ lookAlike: String, plain: String) {
        // Swift's own comparison calls these equal; the lookup keys must not.
        #expect(lookAlike == plain)
        #expect(ExactText(lookAlike) != ExactText(plain))
        #expect(!Set([ExactText(plain)]).contains(ExactText(lookAlike)))
        #expect(
            SignatureKey(team: ExactText(lookAlike), signingIdentifier: ExactText("x"))
                != SignatureKey(team: ExactText(plain), signingIdentifier: ExactText("x"))
        )
    }

    @Test func `the same bytes are the same key, with the same hash`() {
        let text = "/opt/example/bin/example-agent"

        #expect(ExactText(text) == ExactText(String(text.utf8)))
        #expect(ExactText(text).hashValue == ExactText(String(text.utf8)).hashValue)
        #expect(Set([ExactText(text)]).contains(ExactText("/opt/example/bin/" + "example-agent")))
    }

    @Test(arguments: [
        ("whole ASCII", ObservedString("com.example.Kit"), true),
        ("a Kelvin sign", ObservedString("com.example.\u{212A}it"), false),
        ("a Cyrillic letter", ObservedString("com.ex\u{430}mple.Kit"), false),
        ("a decomposed accent", ObservedString("cafe\u{301}"), false),
        ("text that was cut", Record.truncated("com.example.Kit"), false),
    ])
    func `only whole ASCII observed text can be matched`(_ name: String, text: ObservedString, matchable: Bool) {
        #expect(RegistryText.isMatchable(text) == matchable, "\(name)")
    }
}
