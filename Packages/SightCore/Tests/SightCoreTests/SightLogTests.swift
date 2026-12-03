// SPDX-License-Identifier: Apache-2.0

import Foundation
import OSLog
import SightCore
import Testing

/// These tests read back what this test process wrote to the unified log. They expect the system's default, where
/// private values are redacted. On a Mac set up to reveal private data they fail, which is worth knowing too.
struct SightLogTests {
    @Test func `entries go under the product subsystem`() {
        #expect(SightLog.subsystem == SightProduct.bundleIdentifierPrefix)
        #expect(SightLog(.net).category == .net)
    }

    @Test func `values are private in the unified log unless made public`() throws {
        let log = SightLog(.core)
        let host = ObservedString("tracker.example.net")
        let port = 443
        log.notice("SightLogTests one: \(host) on port \(port) seen \(3, privacy: .public) times")

        let entries = try Self.entries(startingWith: "SightLogTests one: ")
        #expect(entries.map(\.composedMessage) == ["SightLogTests one: <private> on port <private> seen 3 times"])
        #expect(entries.first?.subsystem == SightProduct.bundleIdentifierPrefix)
        #expect(entries.first?.category == "SightCore")
        #expect(entries.first?.level == .notice)
    }

    @Test func `each level writes at the unified log's level`() throws {
        let log = SightLog(.vitals)
        log.info("SightLogTests two: info")
        log.notice("SightLogTests two: notice")
        log.error("SightLogTests two: error")
        log.fault("SightLogTests two: fault")

        let levels = try Self.entries(startingWith: "SightLogTests two: ").map(\.level)
        #expect(levels == [.info, .notice, .error, .fault])
    }

    @Test func `values past the limit stay private`() throws {
        let log = SightLog(.net)
        let names = (1 ... 6).map { ObservedString("host\($0).example") }
        log.error(
            """
            SightLogTests three: \(names[0]) \(names[1]) \(names[2]) \(names[3]) \(names[4]) \(names[5]) \
            in \(2, privacy: .public) ms
            """
        )

        let messages = try Self.entries(startingWith: "SightLogTests three: ").map(\.composedMessage)
        #expect(messages == ["SightLogTests three: <private> <private> <private> <private> in 2 ms"])
    }

    /// This process's entries under the product subsystem whose message starts with `prefix`, oldest first.
    private static func entries(startingWith prefix: String) throws -> [OSLogEntryLog] {
        let store = try OSLogStore(scope: .currentProcessIdentifier)
        let predicate = NSPredicate(format: "subsystem == %@", SightLog.subsystem)
        return try store.getEntries(matching: predicate)
            .compactMap { $0 as? OSLogEntryLog }
            .filter { $0.composedMessage.hasPrefix(prefix) }
    }
}
