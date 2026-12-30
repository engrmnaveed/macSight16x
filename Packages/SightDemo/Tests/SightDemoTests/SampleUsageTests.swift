// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightDemo
import SightVitals
import Testing

/// The per-process figures of the sample day (M1-23): the System overview's table as its frames draw it, and the
/// guide's totals that the processes add up to.
struct SampleUsageTests {
    static let snapshot = SampleUsage.snapshot(for: Day.scenario)
    static let gibibyte = SampleVitals.gibibyte
    static let cores = 12.0

    /// The figure a group or a process holds, which every one of the sample's does.
    static func value(_ figure: Observed<Double>) -> Double {
        figure.knownValue ?? .nan
    }

    /// The row's name: an app's, or a lone process's.
    static func name(of group: ProcessGroup, in snapshot: ProcessSnapshot = snapshot) -> String {
        if let app = group.app {
            return app.name.untrusted
        }
        return group.processes.first.flatMap { snapshot.process($0)?.name.knownValue?.untrusted } ?? ""
    }

    // MARK: The table

    /// One row of the System table as the frames draw it (B16, and `SystemSamples.table` in SightUI): the processes,
    /// the CPU as a share of the Mac's, the memory in gibibytes (as the formatter writes memory) and the power.
    struct Row: Sendable, CustomTestStringConvertible {
        let name: String
        let processes: Int
        let cpu: Double
        let memory: Double
        let power: Double

        var testDescription: String {
            name
        }
    }

    static let table = [
        Row(name: "Claude Code", processes: 4, cpu: 0.09, memory: 1.4 * gibibyte, power: 2.4),
        Row(name: "Xcode", processes: 6, cpu: 0.05, memory: 3.2 * gibibyte, power: 1.4),
        Row(name: "Cursor", processes: 9, cpu: 0.04, memory: 1.2 * gibibyte, power: 1.1),
        Row(name: "macOS", processes: 212, cpu: 0.03, memory: 2.1 * gibibyte, power: 0.7),
        Row(name: "Slack", processes: 5, cpu: 0.01, memory: 640 * 1_048_576, power: 0.3),
    ]

    @Test func `the five apps that use the most CPU are the frames' rows, in order, with 33 more below them`() {
        let top = Self.snapshot.topGroups(5, by: .cpu).entries
        #expect(top.map { Self.name(of: $0) } == Self.table.map(\.name))
        #expect(Self.snapshot.groups.count - top.count == 33)
        #expect(Self.snapshot.topGroups(5, by: .cpu).unranked == 0)
    }

    @Test(arguments: table)
    func `a row's figures are the sum of its processes' and read as the frames write them`(row: Row) throws {
        let group = try #require(Self.snapshot.groups.first { Self.name(of: $0) == row.name })
        #expect(group.processes.count == row.processes)
        #expect(abs(Self.value(group.cpu) - row.cpu * Self.cores) < 1e-9, "\(row.name): \(Self.value(group.cpu))")
        // Memory to the digit the table shows: one decimal in binary gigabytes, or whole megabytes under a gigabyte.
        let unit = row.memory >= Self.gibibyte ? Self.gibibyte : 1_048_576
        let tenth = row.memory >= Self.gibibyte ? 10.0 : 1
        #expect((Self.value(group.memory) / unit * tenth).rounded() == (row.memory / unit * tenth).rounded())
        #expect(abs(Self.value(group.energy) - row.power) < 1e-9)
        // And they are the sums of the members' figures, which the group holds as the sampler's does.
        let members = group.processes.compactMap { Self.snapshot.process($0) }
        #expect(members.count == row.processes)
        #expect(abs(members.reduce(0) { $0 + Self.value($1.cpu) } - Self.value(group.cpu)) < 1e-9)
        #expect(members.reduce(0) { $0 + Self.value($1.memory) } == Self.value(group.memory))
        #expect(abs(members.reduce(0) { $0 + Self.value($1.energy) } - Self.value(group.energy)) < 1e-9)
    }

    @Test func `a row opens to the processes of the frames: Claude Code's four`() throws {
        let group = try #require(Self.snapshot.groups.first { Self.name(of: $0) == "Claude Code" })
        let members = group.processes.compactMap { Self.snapshot.process($0) }
        #expect(members.map { $0.name.knownValue?.untrusted ?? "" } == ["node", "git", "node", "node"])
        #expect(members.map(\.key.pid) == [47102, 47240, 47388, 47533])
        // 6%, 1%, 2% and under 1%, as the frame's rows say.
        #expect(members.map { Int((Self.value($0.cpu) / Self.cores * 100).rounded()) } == [6, 1, 2, 0])
        let largest = members.max { Self.value($0.cpu) < Self.value($1.cpu) }
        #expect(largest?.key.pid == 47102)
    }

    @Test func `the panels' three are the frames': CPU, disk and power as drawn, memory with macOS between`() {
        let snapshot = Self.snapshot
        let names = { (measure: ProcessMeasure) in
            snapshot.topGroups(3, by: measure).entries.map { Self.name(of: $0) }
        }
        #expect(names(.cpu) == ["Claude Code", "Xcode", "Cursor"])
        #expect(names(.energy) == ["Claude Code", "Xcode", "Cursor"])
        #expect(names(.disk) == ["Xcode", "Claude Code", "Safari"])
        // The frames draw Xcode, Claude Code and Cursor for memory, which cannot be with a macOS row of 2.1 GB: the
        // table's figure wins, and macOS is second.
        #expect(names(.memory) == ["Xcode", "macOS", "Claude Code"])
        // The figures of the disk panel, in decimal megabytes a second: 11, 7.2 and 3.8.
        let disk = snapshot.topGroups(3, by: .disk).entries.map { Self.value($0.value(of: .disk)) }
        #expect(zip(disk, [11_000_000.0, 7_200_000, 3_800_000]).allSatisfy { abs($0 - $1) < 1e-3 })
    }

    // MARK: The totals

    @Test func `the coverage line is the guide's: your processes, and 214 that could not be read`() throws {
        let line = try CopyGuide.line(after: "| What a list covers, a line each |")
        #expect(line.contains(#""Your processes"; "214""#), "\(line)")
        let coverage = Self.snapshot.coverage
        #expect(Self.snapshot.scope == .sameUser)
        #expect(coverage.notReadable == 214)
        #expect(coverage.exited == 0)
        #expect(coverage.read == Self.snapshot.processes.count)
        #expect(coverage.listed == coverage.read + 214)
        #expect(coverage.read == 236 + 43)
    }

    @Test func `the processes add up to the guide's CPU: 23% of 12 cores, less what none of them accounts for`(
    ) async throws {
        let usage = try await Hour.value(CPUMetric.usage)
        let facts = try await Hour.facts(CPUFacts.self)
        let cores = try #require(facts.logicalCores.knownValue)
        #expect(Double(cores) == Self.cores)
        let attributed = Self.snapshot.processes.reduce(0) { $0 + Self.value($1.cpu) }
        let unattributed = try #require(Self.snapshot.unattributedCPU.knownValue)
        #expect(abs(attributed + unattributed - usage * Double(cores)) < 1e-9)
        // The row's shares are the frames', and what is left is small: the kernel and other accounts, in the sample.
        #expect(unattributed >= 0 && unattributed < 0.1)
        #expect(attributed > 0.9 * usage * Double(cores))
    }

    @Test func `their memory is the app memory of the guide, and within the memory in use`() async throws {
        let app = try await Hour.value(MemoryMetric.app)
        let used = try await Hour.value(MemoryMetric.used)
        let total = Self.snapshot.processes.reduce(0) { $0 + Self.value($1.memory) }
        // One page of 16 KiB is the most the hour's own figure is moved by rounding.
        #expect(abs(total - app) <= 16384, "\(total) of \(app)")
        #expect(total <= used)
    }

    @Test func `their reads and writes stay under the disk's 18 MB/s and 6.0 MB/s, and are nearly all of them`(
    ) async throws {
        let read = try await Hour.value(DiskIOMetrics.readRate)
        let write = try await Hour.value(DiskIOMetrics.writeRate)
        let reads = Self.snapshot.processes.reduce(0) { $0 + Self.value($1.diskRead) }
        let writes = Self.snapshot.processes.reduce(0) { $0 + Self.value($1.diskWrite) }
        #expect(reads <= read && reads >= 0.95 * read, "\(reads) of \(read)")
        #expect(writes <= write && writes >= 0.95 * write, "\(writes) of \(write)")
    }

    @Test func `their power is under the guide's 14.2 W, which also drives the screen and the rest`() throws {
        let line = try CopyGuide.line(after: "**Vitals:**")
        let pattern = try NSRegularExpression(pattern: #"drawing (\d+(?:\.\d+)?) W"#)
        let match = try #require(pattern.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)))
        let draw = try #require(Range(match.range(at: 1), in: line).flatMap { Double(line[$0]) })
        #expect(draw == 14.2)
        let power = Self.snapshot.processes.reduce(0) { $0 + Self.value($1.energy) }
        #expect(power < draw && power > draw / 3, "\(power) W")
    }

    @Test func `no app below the table uses more CPU than Slack, the fifth of it`() {
        let slack = Self.snapshot.groups.first { Self.name(of: $0) == "Slack" }.map { Self.value($0.cpu) } ?? 0
        for group in Self.snapshot.groups where !Self.table.map(\.name).contains(Self.name(of: group)) {
            #expect(Self.value(group.cpu) <= slack, "\(Self.name(of: group))")
        }
        #expect(abs(slack - 0.12) < 1e-9)
    }

    // MARK: What the snapshot holds

    @Test func `every figure of every process and group is known, finite and not negative`() {
        for process in Self.snapshot.processes {
            let figures = [process.cpu, process.memory, process.diskRead, process.diskWrite, process.energy]
            #expect(figures.allSatisfy { $0.knownValue.map { $0.isFinite && $0 >= 0 } ?? false }, "\(process.key.pid)")
            #expect(process.name.knownValue.map { !$0.untrusted.isEmpty && $0.untrusted.utf8.count <= 32 } ?? false)
            #expect(process.path.knownValue.map { $0.untrusted.hasPrefix("/") } ?? false)
        }
        for group in Self.snapshot.groups {
            let figures = [group.cpu, group.memory, group.diskRead, group.diskWrite, group.energy]
            #expect(figures.allSatisfy { $0.knownValue.map { $0.isFinite && $0 >= 0 } ?? false })
        }
    }

    @Test func `processes are in order, each one is in exactly one group, and groups are in order of their first`() {
        let snapshot = Self.snapshot
        #expect(Set(snapshot.processes.map(\.key)).count == snapshot.processes.count)
        #expect(zip(snapshot.processes, snapshot.processes.dropFirst()).allSatisfy { $0.key.precedes($1.key) })
        let grouped = snapshot.groups.flatMap(\.processes)
        #expect(grouped.count == snapshot.processes.count)
        #expect(Set(grouped) == Set(snapshot.processes.map(\.key)))
        for group in snapshot.groups {
            #expect(zip(group.processes, group.processes.dropFirst()).allSatisfy { $0.precedes($1) })
            #expect(!group.processes.isEmpty)
        }
        let firsts = snapshot.groups.compactMap(\.processes.first)
        #expect(zip(firsts, firsts.dropFirst()).allSatisfy { $0.precedes($1) })
        #expect(Set(snapshot.groups.map(\.id)).count == snapshot.groups.count)
    }

    @Test func `a group is its app bundle, which its processes' paths say, or one process of its own`() {
        let macOS = AppBundle(path: ObservedString("/System/Library"), name: ObservedString("macOS"))
        for group in Self.snapshot.groups {
            let members = group.processes.compactMap { Self.snapshot.process($0) }
            #expect(members.count == group.processes.count)
            if let app = group.app {
                #expect(group.id == .app(app.path))
                #expect(members.allSatisfy { $0.app == app })
                if app == macOS {
                    // The frames' one row for the system's services: made up, in no bundle on disk (see SampleUsage).
                    #expect(members.count == 212)
                } else {
                    for member in members {
                        let path = member.path.knownValue ?? ObservedString("")
                        #expect(AppBundle.containing(executable: path) == app, "\(path.untrusted)")
                    }
                }
            } else {
                #expect(members.count == 1)
                #expect(group.id == .process(group.processes[0]))
                #expect(members[0].app == nil)
                #expect(AppBundle.containing(executable: members[0].path.knownValue ?? ObservedString("")) == nil)
            }
        }
    }

    @Test func `the sample day's own processes keep their keys, so one process is one in every provider`() {
        let scenario = Self.snapshot.processes
        let keys = Dictionary(
            Day.scenario.processes.map { ($0.key.pid, $0.key) },
            uniquingKeysWith: { first, _ in first }
        )
        let shared = scenario.filter { keys[$0.key.pid] != nil }
        // Claude Code's git, 47240, is a command of its session that still runs at 10:02 (`SampleDay.commandRows`),
        // 47388 is its second session's own process, and 38104 is aider, which has run since the day before.
        #expect(Set(shared.map(\.key.pid))
            == [611, 812, 902, 915, 921, 930, 944, 38104, 45120, 46010, 47102, 47240, 47388])
        #expect(shared.allSatisfy { keys[$0.key.pid] == $0.key })
        // And none of the person's that runs at 10:02 is missing from the list, which covers "Your processes".
        let running = Day.scenario.processes.filter { Day.whetherOwnedByPerson($0) && $0.exit == nil }
        #expect(Set(running.map(\.key)) == Set(shared.map(\.key)))
        // None starts after "now".
        #expect(scenario.allSatisfy { $0.key.startDate <= Day.now })
    }

    @Test func `its names, paths and numbers are sample data: no home folder, no account, no process of this Mac`() {
        let account = NSUserName().lowercased()
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        for process in Self.snapshot.processes {
            let text = [process.name.knownValue?.untrusted, process.path.knownValue?.untrusted]
                .compactMap(\.self).joined(separator: " ")
            #expect(!text.contains("/Users/") && !text.contains(home), "\(text)")
            #expect(account.count < 3 || !text.lowercased().contains(account), "\(text)")
        }
        for group in Self.snapshot.groups {
            let bundle = group.app?.path.untrusted
            #expect(bundle?.contains("/Users/") != true)
        }
    }

    // MARK: Nothing is read, and nothing varies

    @Test func `the same scenario gives the same snapshot, and a time zone moves only its times`() throws {
        #expect(SampleUsage.snapshot(for: DemoScenario(now: Day.now)) == Self.snapshot)
        for identifier in ["America/Los_Angeles", "Asia/Kathmandu", "Pacific/Chatham"] {
            let zone = try #require(TimeZone(identifier: identifier))
            let now = DemoScenario.sampleNow(in: zone)
            let there = SampleUsage.snapshot(for: DemoScenario(now: now))
            #expect(there.time.timeIntervalSince(Self.snapshot.time) == now.timeIntervalSince(Day.now))
            #expect(there.coverage == Self.snapshot.coverage && there.scope == Self.snapshot.scope)
            #expect(there.unattributedCPU == Self.snapshot.unattributedCPU)
            #expect(there.processes.map(\.key.pid) == Self.snapshot.processes.map(\.key.pid))
            #expect(there.processes.map(\.cpu) == Self.snapshot.processes.map(\.cpu))
            #expect(there.processes.map(\.memory) == Self.snapshot.processes.map(\.memory))
            #expect(there.processes.map(\.name) == Self.snapshot.processes.map(\.name))
            #expect(there.groups.map(\.cpu) == Self.snapshot.groups.map(\.cpu))
        }
    }

    @Test func `the figures are written out exactly`() throws {
        // A few of them, which anything read from a Mac would change.
        let snapshot = Self.snapshot
        let cursor = try #require(snapshot.processes.first { $0.key.pid == 46011 })
        #expect(cursor.name.knownValue?.untrusted == "Cursor Helper (Renderer)")
        #expect(cursor.cpu == .known(0.012 * 12))
        #expect(cursor.memory == .known(310_000_000))
        let xcode = try #require(snapshot.processes.first { $0.key.pid == 944 })
        #expect(xcode.memory == .known(2_254_857_830))
        #expect(xcode.diskRead == .known(5_700_000))
        #expect(snapshot.processes.count == 279 && snapshot.groups.count == 38)
        #expect(snapshot.unattributedCPU.knownValue.map { abs($0 - (0.23 * 12 - 2.72)) < 1e-9 } == true)
    }
}
