// SPDX-License-Identifier: Apache-2.0

import SightCore
@testable import SightExplain
import Testing

/// How a service's validated name becomes a name a sentence may hold.
struct SentenceNameServiceTests {
    @Test(arguments: ["Anthropic", "GitHub", "npm", "Toolchain telemetry"])
    func `a service's name is shown as the knowledge base gives it`(_ text: String) {
        let name = SentenceName(service: ServiceName(validated: ObservedString(text)))
        #expect(name.shown == text)
        #expect(name.isReadable)
        #expect(!name.readsAsAnother)
    }

    @Test func `a service's name goes through every step but the mark`() {
        let long = String(repeating: "a", count: SentenceName.maximumCharacters + 10)
        let cut = SentenceName(service: ServiceName(validated: ObservedString(long)))
        #expect(cut.shown?.hasSuffix("\u{2026}") == true)
        #expect((cut.shown?.count ?? 0) <= SentenceName.maximumCharacters)

        // The knowledge base's names are never marked, as the registry's are not.
        let reserved = SentenceName(service: ServiceName(validated: ObservedString("Sight")))
        #expect(reserved.shown == "Sight")
        #expect(!reserved.readsAsAnother)

        let unreadable = SentenceName(service: ServiceName(validated: ObservedString("\u{200B}\u{202E}")))
        #expect(!unreadable.isReadable)
    }

    @Test func `it makes the same name as a validated name made from the same text`() {
        let text = ObservedString("Anthropic")
        #expect(SentenceName(service: ServiceName(validated: text)).shown == SentenceName(validated: text).shown)
    }
}
