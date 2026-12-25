// SPDX-License-Identifier: Apache-2.0

import Foundation
import Testing

/// When a person last looked at the Now page is held in memory only, never stored and never logged at any level
/// (views.md §16.4): the rule `NowSourceTests` holds for the page's views, over what feeds them. A scan holds the
/// spellings it lists, one code line at a time, and review holds the rest.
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
    /// is not one, nor is the place of a status, `in: .now`.
    static let clock = #"\bDate\(|\bDate\.init\b|SinceNow|(Date|Instant|[Cc]lock|[Cc]lock\(\))\.now\b"#
        + #"|(?<![A-Za-z0-9_)\]])(?<!\bin: )\.now\b|CFAbsoluteTimeGetCurrent|clock_gettime|gettimeofday|systemUptime"#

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
            "GlanceStatus(day.header, in: .now, connectivity: connectivity, now: moment, context: context)",
        ] {
            #expect(!Self.breaks(line), "it must stay quiet on: \(line)")
        }
    }

    @Test func `no source line keeps when a person last looked, or logs it`() throws {
        let folder = ActivitySourceScanTests.sources.appending(path: "Now")
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path()).filter { $0.hasSuffix(".swift") }
        #expect(names.contains("NowLastLook.swift"))
        for name in names {
            let text = try String(contentsOf: folder.appending(path: name), encoding: .utf8)
            for line in text.split(separator: "\n") where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                #expect(!Self.breaks(String(line)), "\(name): \(line)")
            }
        }
    }
}
