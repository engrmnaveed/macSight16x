// SPDX-License-Identifier: Apache-2.0

import SightPolicy
import Testing

/// Category and service keys follow the registry's rule for keys: 1 to 64 bytes of `a` to `z`, `0` to `9` and `-`.
@Suite("Category and service keys")
struct CategoryKeyTests {
    @Test(arguments: [
        ("empty", ""),
        ("65 bytes", String(repeating: "a", count: 65)),
        ("upper case", "Code-Hosting"),
        ("a space", "code hosting"),
        ("an underscore", "code_hosting"),
        ("a Kelvin sign", "\u{212A}it"),
    ])
    func `a key that is not of the form is refused`(_ what: String, text: String) {
        #expect(throws: ModelRefusal.keyNotAllowed, "\(what)") { try CategoryKey(text) }
        #expect(throws: ModelRefusal.keyNotAllowed, "\(what)") { try ServiceKey(text) }
        #expect(throws: (any Error).self, "\(what)") { try Coding.decode(CategoryKey.self, json: "\"\(text)\"") }
    }

    @Test func `keys of the form are read, and the well-known categories are of it`() throws {
        #expect(try CategoryKey("a").rawValue == "a")
        #expect(try ServiceKey(String(repeating: "a", count: 64)).rawValue.utf8.count == 64)
        #expect(try CategoryKey("code-hosting") == .codeHosting)
        #expect(try CategoryKey("package-registries") == .packageRegistries)
        #expect(try CategoryKey("documentation") == .documentation)
        #expect(try Coding.throughJSON(CategoryKey.documentation) == .documentation)
    }
}
