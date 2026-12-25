// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

// Reads: App

/// When a person last looked at the Now page is held in memory only, never stored and never logged at any level
/// (views.md §16.4): the rule `NowSourceTests` holds for the page's views, over every file here and in the app that
/// knows of the last look, wherever it stands. A scan holds the spellings it lists, one code line at a time, and review
/// holds the rest.
@Suite(.hangCeiling)
struct NowLookSourceTests {
    /// What would keep it beyond the value it came in: a setting, a file, a store, the state the system restores or
    /// hands to another device, the keychain, a form it could be written in, or a variable that the whole process
    /// shares, also one behind a lock.
    static let keeping = [
        "UserDefaults", "AppStorage", "SceneStorage", "CFPreferences", "NSUbiquitousKeyValueStore", "FileManager",
        "FileHandle", "OutputStream", "fopen(", "fputs(", "fwrite(", "write(to", "NSKeyedArchiver", "userActivity",
        "NSUserActivity", "Pasteboard", "NotificationCenter", "SecItem", "nonisolated(unsafe)", "Mutex", "Lock(",
        "Atomic", "Codable", "Encodable", "Encoder", "AppSettings", "SightStore", "static var ",
    ]

    /// What would write it to a log.
    static let logging = [
        "SightLog", "Logger", "print(", "Print(", "NSLog", "os_log", "dump(", "Signposter", "standardError",
        "standardOutput",
    ]

    /// What would read the clock: the look is of a read, whose moment is given. A date or an instant of this moment is
    /// had by its type, by a clock, by `.now` alone or by the system's own calls. The `now` of a value that was given
    /// is not one, nor is a name that is written out with its type, as the page's is on the attention board.
    static let clock = #"\bDate\(|\bDate\.init\b|SinceNow|(Date|Instant|[Cc]lock|[Cc]lock\(\))\.now\b"#
        + #"|(?<![A-Za-z0-9_)\]])\.now\b|CFAbsoluteTimeGetCurrent|clock_gettime|gettimeofday|systemUptime"#

    static func breaks(_ line: String) -> Bool {
        (keeping + logging).contains { line.contains($0) }
            || line.range(of: clock, options: .regularExpression) != nil
    }

    @Test func `the rule fires on what would keep it or log it, and on nothing else`() {
        for line in [
            "UserDefaults.standard.set(moment, forKey: \"look\")", "try data.write(to: file)", "static var last: Date?",
            "public final class NowLastLook: Codable {", "SightLog(.presentation).info(\"\\(moment)\")",
            "print(moment)", "moment = Date()", "moment = Date.now", "settings.look = AppSettings.Look(moment)",
            "let moment: Date = .now", "look.showed(connectionsReadThrough: through, at: .now)", "ContinuousClock.now",
            "SuspendingClock().now", "CFAbsoluteTimeGetCurrent()", "try text.write(toFile: path, atomically: true)",
            "fputs(text, stderr)", "SecItemAdd(query, nil)", "static let last = Mutex<Date?>(nil)",
            "static let last = OSAllocatedUnfairLock(initialState: Date?.none)",
        ] {
            #expect(Self.breaks(line), "it must fire on: \(line)")
        }
        for line in [
            "private(set) var moment: Date?", "seen = min(through, moment)", "public init(staysAt moment: Date) {",
            "public nonisolated static let placeholder = \"<last look>\"", "let moment = now()", "at: timeline.now,",
            "GlanceStatus(day.header, in: .window, connectivity: connectivity, now: moment, context: context)",
            "board?.claim($0, for: AttentionBoard.Consumer.now)",
        ] {
            #expect(!Self.breaks(line), "it must stay quiet on: \(line)")
        }
    }

    /// Whether code names the last look: the class, a value of it, or the moment as it is handed on.
    static func knows(_ code: [Substring]) -> Bool {
        code.contains { $0.contains("NowLastLook") || $0.contains("lastLook") }
    }

    /// The one file of the page that writes to the log knows of no look, so it is none of these.
    @Test func `no source line that knows when a person last looked keeps it or logs it`() throws {
        let sources = ActivitySourceScanTests.sources
        let paths = try FileManager.default.subpathsOfDirectory(atPath: sources.path())
            .filter { $0.hasSuffix(".swift") }
        var found: Set<String> = []
        for path in paths {
            let text = try String(contentsOf: sources.appending(path: path), encoding: .utf8)
            let code = text.split(separator: "\n").filter {
                !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//")
            }
            guard Self.knows(code) else { continue }
            found.insert(path)
            for line in code {
                #expect(!Self.breaks(String(line)), "\(path): \(line)")
            }
        }
        #expect(found.isSuperset(of: [
            "Now/NowLastLook.swift", "Now/NowFeed.swift", "Now/NowWording.swift", "VitalsWiring+Now.swift",
            "Activity/ActivityFeed+Now.swift", "Activity/ActivityWording+Now.swift",
        ]))
        #expect(paths.contains("Now/NowLog.swift") && !found.contains("Now/NowLog.swift"))
    }

    /// The app keeps it for the run, in the maker of the page's feeds. It has the settings and the store at hand.
    @Test func `one file of the app knows when a person last looked, and neither keeps it nor logs it`() throws {
        typealias App = SettingsWindowSourceTests
        #expect(try App.files(with: "NowLastLook") == ["NowFeeds.swift"])
        #expect(try App.files(with: "lastLook") == ["NowFeeds.swift"])
        for line in try HoldWindowSourceTests.code("NowFeeds.swift") {
            #expect(!Self.breaks(line), "\(line)")
        }
    }
}
