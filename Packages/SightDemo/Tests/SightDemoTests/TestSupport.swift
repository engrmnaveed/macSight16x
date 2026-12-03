// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightDemo
import SightNet
import Synchronization
import Testing

/// The sample day as the tests see it: "now" is 10:02 UTC on the copy guide's Wednesday.
enum Day {
    static let now = DemoScenario.sampleNow(in: .gmt)
    static let scenario = DemoScenario(now: now)

    /// A clock time on the sample day, in UTC.
    static func at(_ hour: Int, _ minute: Int, _ second: Int = 0) -> Date {
        scenario.dayStart.addingTimeInterval(TimeInterval(hour * 3600 + minute * 60 + second))
    }

    /// A clock time written as the copy guide writes it: "09:12".
    static func clockText(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? -1, parts.minute ?? -1)
    }

    /// Sizes and durations as the copy guide writes them.
    static let formatter = SightFormatter(
        locale: Locale(identifier: "en_GB"),
        calendar: Calendar(identifier: .gregorian),
        timeZone: .gmt
    )

    static func whetherOwnedByPerson(_ process: ObservedProcess) -> Bool {
        process.ownerUserID == .known(DemoScenario.personUserID)
    }
}

/// Reads every event a stream reports until it finishes.
func collect<Event>(_ stream: AsyncStream<Event>) async -> [Event] {
    var events: [Event] = []
    for await event in stream {
        events.append(event)
    }
    return events
}

/// Collects a stream's events in the background, so a test can look at what has arrived so far.
final class Collector<Event: Sendable>: Sendable {
    private final class Received: Sendable {
        let events = Mutex<[Event]>([])
    }

    private let received = Received()
    private let task: Task<Void, Never>

    init(_ stream: AsyncStream<Event>) {
        let received = received
        task = Task {
            for await event in stream {
                received.events.withLock { $0.append(event) }
            }
        }
    }

    var events: [Event] {
        received.events.withLock { $0 }
    }

    /// Waits for the stream to finish, then returns everything it reported.
    func finished() async -> [Event] {
        await task.value
        return events
    }
}

extension ConnectionEvent {
    /// The record an `appeared` or `updated` event carries.
    var record: ObservedConnection? {
        switch self {
        case let .appeared(connection), let .updated(connection): connection
        case .ended, .gap: nil
        }
    }

    var isAppeared: Bool {
        if case .appeared = self {
            true
        } else {
            false
        }
    }

    /// The moment the event reports.
    var time: Date {
        switch self {
        case let .appeared(connection): connection.firstSeen
        case let .updated(connection): connection.lastSeen
        case let .ended(_, end): end.time
        case let .gap(gap): gap.to
        }
    }
}

extension ProcessEvent {
    /// The record an `appeared` or `changed` event carries.
    var record: ObservedProcess? {
        switch self {
        case let .appeared(process), let .changed(process): process
        case .exited, .gap: nil
        }
    }

    var isAppeared: Bool {
        if case .appeared = self {
            true
        } else {
            false
        }
    }
}

/// The sample tables in `docs/design/copy-guide.md` §8, read from the guide itself so that the fixtures
/// cannot drift from it unnoticed.
enum CopyGuide {
    static let url = URL(filePath: #filePath)
        .deletingLastPathComponent() // SightDemoTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // SightDemo
        .deletingLastPathComponent() // Packages
        .deletingLastPathComponent() // the repository
        .appending(path: "docs/design/copy-guide.md")

    /// The rows of the first table after the line that starts with `heading`, as cells without backticks.
    /// The header and the separator line are left out.
    static func table(after heading: String) throws -> [[String]] {
        let text = try String(contentsOf: url, encoding: .utf8)
        let lines = text.components(separatedBy: "\n")
        let start = try #require(
            lines.firstIndex { $0.hasPrefix(heading) },
            "The copy guide has no line starting with \(heading)"
        )
        let table = lines[(start + 1)...]
            .drop { !$0.hasPrefix("|") }
            .prefix { $0.hasPrefix("|") }
        return table.dropFirst(2).map { line in
            line.split(separator: "|", omittingEmptySubsequences: false)
                .dropFirst()
                .dropLast()
                .map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "`", with: "") }
        }
    }
}
