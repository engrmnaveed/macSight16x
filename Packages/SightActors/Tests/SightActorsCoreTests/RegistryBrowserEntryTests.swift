// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import Testing

/// What a registry file may say of a browser: that it is one, and not that it starts sessions.
@Suite("Entries that are browsers")
struct RegistryBrowserEntryTests {
    /// An entry of one kind and surface that starts sessions or does not.
    struct Case: Sendable, CustomTestStringConvertible {
        let kind: RegistryEntry.Kind
        let surface: RegistryEntry.Surface
        let startsSessions: Bool

        static let all: [Case] = RegistryEntry.Kind.allCases.flatMap { kind in
            RegistryEntry.Surface.allCases.flatMap { surface in
                [true, false].map { Case(kind: kind, surface: surface, startsSessions: $0) }
            }
        }

        /// The refusal, worked out apart from the reader: an app never starts sessions, and nor does a browser.
        var refusal: RegistryRefusal? {
            switch (startsSessions, kind, surface) {
            case (false, _, _): nil
            case (true, .app, _): .appStartsSessions
            case (true, _, .browser): .browserStartsSessions
            case (true, _, _): nil
            }
        }

        var entry: JSONValue {
            File.entry(
                kind: .string(kind.rawValue),
                surface: .string(surface.rawValue),
                sessionRoot: .bool(startsSessions)
            )
        }

        var testDescription: String {
            "\(kind.rawValue), \(surface.rawValue), \(startsSessions ? "starts sessions" : "starts none")"
        }
    }

    @Test(arguments: Case.all)
    func `an entry is refused for starting sessions only as an app or as a browser`(_ test: Case) {
        #expect(File.refusal(withEntry(test.entry)) == test.refusal)
    }

    @Test func `one browser that starts sessions refuses the whole file, wherever it stands`() {
        let sound = File.entry()
        let browser = File.entry(
            key: "example-browser",
            surface: "browser",
            match: [File.signature(id: "com.example.browser")]
        )

        #expect(File.refusal(File.file(agents: [sound, browser])) == .browserStartsSessions)
        #expect(File.refusal(File.file(agents: [browser, sound])) == .browserStartsSessions)
    }

    /// So a program cannot be listed as an agent by one entry and as a browser by another of the same file.
    @Test func `a browser's signature in an entry that starts sessions refuses the file`() {
        let agent = File.entry()
        let browser = File.entry(key: "example-browser", kind: "app", surface: "browser", sessionRoot: false)

        #expect(File.refusal(File.file(agents: [agent, browser])) == .repeatedSignature)
    }

    @Test func `a person is told that such a file could not be checked`() {
        #expect(RegistryRefusal.browserStartsSessions.kind == .malformed)
    }
}
