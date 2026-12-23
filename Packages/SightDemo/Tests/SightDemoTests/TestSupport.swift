// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightDemo
import SightNet
import SightVitals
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

/// The demo vitals as the tests read them.
enum Hour {
    /// A provider whose clock stands at the sample day's "now". No test moves this clock.
    static let atNow = DemoVitalsProvider(scenario: Day.scenario, clock: DemoClock(start: Day.now))

    /// The provider of a session on a sample Mac, played to "now".
    static func atNow(on mac: DemoMac) -> DemoVitalsProvider {
        let session = DemoSession(scenario: Day.scenario, mac: mac)
        session.start()
        return session.vitals
    }

    /// The seconds between two reads of each source demo mode serves: its rule's interval while watched.
    static let intervals: [MetricSourceID: Int] = [
        "cpu": 1, "memory": 1, "network": 1, "disk.space": 10, "disk.io": 1, "battery": 5, "power": 5,
        "gpu": 1, "thermal": 1, "temperature": 2, "fans": 1, "component.power": 5,
    ]

    /// The sources that are read only while someone looks, so history has nothing of them from before the hour.
    static let readOnlyWhileWatched: Set<MetricSourceID> = ["temperature", "component.power"]

    /// The seconds in the hour.
    static let seconds = 3600

    /// A provider on a clock of its own, standing at `time`.
    static func provider(at time: Date) -> (DemoVitalsProvider, DemoClock) {
        let clock = DemoClock(start: time)
        return (DemoVitalsProvider(scenario: Day.scenario, clock: clock), clock)
    }

    /// The newest known value of a metric at "now".
    static func value(_ name: MetricName, _ instance: MetricInstance? = nil) async throws -> Double {
        let point = try #require(
            await atNow.latest(of: MetricID(name, instance: instance)),
            "No point of \(name.text)"
        )
        return try #require(point.value.knownValue, "\(name.text) is not known at now")
    }

    /// A source's facts at "now", which must be known.
    static func facts<Facts: VitalsFacts>(_ type: Facts.Type) async throws -> Facts {
        try #require(await atNow.facts(type).knownValue, "No facts of \(Facts.source.text)")
    }
}

extension Observed {
    /// The value, or `nil` when it is unknown.
    var knownValue: Value? {
        if case let .known(value) = self {
            return value
        }
        return nil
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
    /// The record an `appeared`, `updated` or `ended` event carries.
    var record: ObservedConnection? {
        switch self {
        case let .appeared(connection), let .updated(connection), let .ended(connection): connection
        case .gap, .resynchronized, .lookedAt: nil
        }
    }

    var isAppeared: Bool {
        if case .appeared = self {
            true
        } else {
            false
        }
    }

    var isUpdated: Bool {
        if case .updated = self {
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
        case let .ended(connection): connection.end?.time ?? connection.lastSeen
        case let .gap(gap): gap.to
        case let .lookedAt(moment): moment
        // A marker reports no moment of its own, and demo mode never falls behind to send one.
        case .resynchronized: .distantPast
        }
    }
}

extension ProcessEvent {
    /// The record an `appeared`, `changed` or `exited` event carries.
    var record: ObservedProcess? {
        switch self {
        case let .appeared(process), let .changed(process), let .exited(process): process
        case .gap, .resynchronized, .firstPassEnded: nil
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

    /// The rest of the first line that starts with `label`, without the label and the spaces after it.
    static func line(after label: String) throws -> String {
        let text = try String(contentsOf: url, encoding: .utf8)
        let line = try #require(
            text.components(separatedBy: "\n").first { $0.hasPrefix(label) },
            "The copy guide has no line starting with \(label)"
        )
        return String(line.dropFirst(label.count)).trimmingCharacters(in: .whitespaces)
    }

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

extension Array {
    /// The array's elements changed one after another by an asynchronous call.
    func asyncMap<Result>(_ transform: (Element) async throws -> Result) async rethrows -> [Result] {
        var results: [Result] = []
        for element in self {
            try await results.append(transform(element))
        }
        return results
    }
}
