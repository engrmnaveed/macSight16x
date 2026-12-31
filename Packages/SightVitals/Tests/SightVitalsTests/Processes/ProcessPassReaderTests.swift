// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Testing

/// One pass over a scripted process list: what is read, what is counted, what is asked, and what is never mixed up.
struct ProcessPassReaderTests {
    typealias System = ScriptedProcessSystem

    private func pass(
        _ system: System,
        cache: inout ProcessIdentityCache,
        user: uid_t? = System.user
    ) throws -> ProcessPass {
        try #require(ProcessPassReader.read(from: system, user: user, scope: .sameUser, cache: &cache))
    }

    @Test func `a readable process is read with its key, name, path and counters`() throws {
        let system = System()
        system.add(10, usages: [.found(System.usage(cpu: 5_000_000_000, footprint: 4096))])
        var cache = ProcessIdentityCache()
        let result = try pass(system, cache: &cache)
        let process = try #require(result.processes.first)
        #expect(result.processes.count == 1)
        #expect(process.key == ProcessFixtures.key(10))
        #expect(process.name == .known(ObservedString("tool")))
        #expect(process.path == .known(ObservedString(ProcessFixtures.Paths.tool)))
        #expect(process.cpuTime == 5_000_000_000)
        #expect(process.footprint == 4096)
        #expect(result.coverage == ProcessCoverage(read: 1, notReadable: 0, exited: 0))
        #expect(result.scope == .sameUser)
    }

    @Test func `another account's process is counted as not readable and never asked anything`() throws {
        let system = System()
        system.add(10)
        system.addOther(20)
        system.addOther(21)
        var cache = ProcessIdentityCache()
        let result = try pass(system, cache: &cache)
        #expect(result.processes.map(\.key.pid) == [10])
        #expect(result.coverage == ProcessCoverage(read: 1, notReadable: 2, exited: 0))
        #expect(system.calls(to: 20) == System.Calls())
    }

    @Test func `a process of one's own that the system refuses is counted as not readable and has no record`() throws {
        let system = System()
        system.add(10)
        system.add(20, usages: [.refused])
        system.add(30, identities: [.refused])
        system.add(40, usages: [.failed])
        system.add(50, usages: [.found(System.usage()), .refused])
        var cache = ProcessIdentityCache()
        let result = try pass(system, cache: &cache)
        #expect(result.processes.map(\.key.pid) == [10])
        #expect(result.coverage == ProcessCoverage(read: 1, notReadable: 4, exited: 0))
        #expect(result.coverage.listed == 5)
    }

    @Test func `a process that exits between the listing and the read is counted as exited`() throws {
        let system = System()
        system.add(10)
        system.add(20, usages: [.gone])
        system.add(30, usages: [.found(System.usage(hasExited: true))])
        system.add(40, identities: [.gone])
        system.add(
            50,
            identities: [.found(ProcessIdentity(key: ProcessFixtures.key(50), name: .known("z"), isZombie: true))]
        )
        system.add(60, usages: [.found(System.usage()), .gone])
        var cache = ProcessIdentityCache()
        let result = try pass(system, cache: &cache)
        #expect(result.processes.map(\.key.pid) == [10])
        #expect(result.coverage == ProcessCoverage(read: 1, notReadable: 0, exited: 5))
    }

    @Test func `a pid given to a new process during its read keeps neither process's counters`() throws {
        let system = System()
        // The first read of the counters finds one process; by the second, the pid belongs to one that started later.
        system.add(10, usages: [.found(System.usage(cpu: 9, started: 100)), .found(System.usage(cpu: 1, started: 200))])
        var cache = ProcessIdentityCache()
        let result = try pass(system, cache: &cache)
        #expect(result.processes.isEmpty)
        #expect(result.coverage == ProcessCoverage(read: 0, notReadable: 0, exited: 1))
        #expect(cache.entry(for: 10, started: 100, executable: System.usage().executable) == nil)
    }

    @Test func `a pid given to a new process between passes is read as the new process`() throws {
        let system = System()
        system.add(10, usages: [.found(System.usage(started: 100))])
        var cache = ProcessIdentityCache()
        _ = try pass(system, cache: &cache)
        system.add(
            10,
            identities: [.found(System.identity(10, start: ProcessFixtures.start + 1))],
            usages: [.found(System.usage(started: 200))]
        )
        let result = try pass(system, cache: &cache)
        #expect(result.processes.first?.key == ProcessFixtures.key(10, start: ProcessFixtures.start + 1))
        #expect(system.calls(to: 10).identity == 1)
    }

    @Test func `a known process costs one call a pass`() throws {
        let system = System()
        system.add(10)
        var cache = ProcessIdentityCache()
        _ = try pass(system, cache: &cache)
        #expect(system.calls(to: 10) == System.Calls(identity: 1, usage: 2, path: 1))
        _ = try pass(system, cache: &cache)
        _ = try pass(system, cache: &cache)
        #expect(system.calls(to: 10) == System.Calls(identity: 1, usage: 4, path: 1))
    }

    @Test func `a fresh service path keeps a copy with the same UUID out`() throws {
        let system = System()
        var cache = ProcessIdentityCache()
        let service = "/System/Library/Frameworks/Example.framework/XPCServices/worker"
        system.add(10, path: .found(service))
        system.add(11, path: .found("/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder"))
        system.add(12, path: .found("/usr/libexec/cups/tool"))
        _ = try pass(system, cache: &cache)
        // A copy can have the same executable UUID.
        let copyIdentity = System.identity(10, name: "copy")
        system.add(10, identities: [.found(copyIdentity)], path: .found(ProcessFixtures.Paths.tool))
        let copy = try #require(pass(system, cache: &cache).processes.first)
        #expect(copy.path == .known(ObservedString(ProcessFixtures.Paths.tool)))
        #expect(copy.name == .known(ObservedString("copy")))
        #expect(system.calls(to: 10) == System.Calls(identity: 1, usage: 2, path: 1))
        for pid: Int32 in [11, 12] {
            #expect(system.calls(to: pid) == System.Calls(identity: 1, usage: 3, path: 1))
        }
    }

    @Test func `a failed path and exec during recovery both lose the service identity`() throws {
        let system = System()
        var cache = ProcessIdentityCache()
        let service = "/usr/libexec/worker"
        system.add(10, path: .found(service))
        _ = try pass(system, cache: &cache)
        system.add(10, path: .failed)
        #expect(try pass(system, cache: &cache).processes.first?.path == .unknown(.notReported))
        let changed = System.usage(executable: 2)
        system.add(10, usages: [.found(System.usage()), .found(changed)], path: .found(service))
        let crossed = try pass(system, cache: &cache)
        #expect(crossed.coverage == ProcessCoverage(read: 1, notReadable: 0, exited: 0))
        #expect(crossed.processes.first?.path == .unknown(.notReported))
        #expect(crossed.processes.first?.name == .unknown(.notReported))
        system.add(10, usages: [.found(changed)], path: .found(ProcessFixtures.Paths.app))
        #expect(try pass(system, cache: &cache).processes.first?.app?.name.untrusted == "Example")
    }

    @Test func `a process that starts another program is asked again who it is`() throws {
        let system = System()
        system.add(10)
        var cache = ProcessIdentityCache()
        _ = try pass(system, cache: &cache)
        system.add(
            10,
            identities: [.found(System.identity(10, name: "other"))],
            usages: [.found(System.usage(executable: 2))],
            path: .found(ProcessFixtures.Paths.app)
        )
        let after = try pass(system, cache: &cache)
        let process = try #require(after.processes.first)
        #expect(system.calls(to: 10).identity == 1)
        #expect(process.key == ProcessFixtures.key(10))
        #expect(process.name == .known(ObservedString("other")))
        #expect(process.path == .known(ObservedString(ProcessFixtures.Paths.app)))
        #expect(process.app?.name.untrusted == "Example")
    }

    @Test func `a path the system does not give is unknown, the process is still read, and the next pass asks again`(
    ) throws {
        let system = System()
        system.add(10, path: .refused)
        var cache = ProcessIdentityCache()
        let first = try pass(system, cache: &cache)
        #expect(first.processes.first?.path == .unknown(.notReported))
        #expect(first.processes.first?.app == nil)
        _ = try pass(system, cache: &cache)
        #expect(system.calls(to: 10).path == 2)
    }

    @Test func `a process that is gone is no longer held`() throws {
        let system = System()
        system.add(10)
        system.add(20)
        var cache = ProcessIdentityCache()
        _ = try pass(system, cache: &cache)
        #expect(cache.count == 2)
        system.listOwn([10])
        _ = try pass(system, cache: &cache)
        #expect(cache.count == 1)
    }

    @Test func `one of the person's processes that ends between the lists is counted as exited`() throws {
        let system = System()
        system.add(10)
        system.addOther(20)
        // Process 30 is in the first list of every pid, then gone from the person's list and from the last list.
        system.giveAllLists([[10, 20, 30], [10, 20]])
        var cache = ProcessIdentityCache()
        let result = try pass(system, cache: &cache)
        #expect(result.coverage == ProcessCoverage(read: 1, notReadable: 1, exited: 1))
    }

    @Test func `a process that starts between the lists is read`() throws {
        let system = System()
        system.add(10)
        system.add(11)
        // Process 11 is not in the first list of every pid, only in the person's list taken after it.
        system.giveAllLists([[10], [10, 11]])
        var cache = ProcessIdentityCache()
        let result = try pass(system, cache: &cache)
        #expect(result.processes.map(\.key.pid) == [10, 11])
        #expect(result.coverage == ProcessCoverage(read: 2, notReadable: 0, exited: 0))
    }

    @Test func `a pass is timed with the ticks, before the lists`() throws {
        let system = System()
        system.add(10)
        system.setTime(42)
        var cache = ProcessIdentityCache()
        #expect(try pass(system, cache: &cache).time == ProcessFixtures.time(42))
    }

    @Test func `a pid listed twice is read and counted once`() throws {
        let system = System()
        system.add(10)
        system.listOwn([10, 10, -1])
        var cache = ProcessIdentityCache()
        #expect(try pass(system, cache: &cache).coverage.listed == 1)
    }

    @Test func `an unreadable list fails the pass`() {
        let system = System()
        system.listOwn(nil)
        var cache = ProcessIdentityCache()
        #expect(ProcessPassReader.read(from: system, user: System.user, scope: .sameUser, cache: &cache) == nil)
    }

    @Test func `with no user, every listed process is asked`() throws {
        let system = System()
        system.add(10)
        system.addOther(20)
        var cache = ProcessIdentityCache()
        let result = try pass(system, cache: &cache, user: nil)
        #expect(system.calls(to: 20).usage == 1)
        #expect(result.coverage == ProcessCoverage(read: 1, notReadable: 1, exited: 0))
    }

    @Test func `the machine's ticks are part of the pass, and unknown when the system does not give them`() throws {
        let system = System()
        system.add(10)
        var cache = ProcessIdentityCache()
        #expect(try pass(system, cache: &cache).coreTicks == .unknown(.notReported))
        let ticks = [CPUTicks(user: 1, system: 2, idle: 3, nice: 0)]
        system.setTicks(ticks)
        #expect(try pass(system, cache: &cache).coreTicks == .known(ticks))
    }
}

/// Names and paths are text only when their bytes are UTF-8.
struct UTF8TextTests {
    @Test func `a name cut inside a character keeps the characters before it`() {
        // "café" with its last character cut after the first of its two bytes.
        let cut: [UInt8] = [0x63, 0x61, 0x66, 0xC3]
        #expect(UTF8Text.decode(cut) == "caf")
        #expect(UTF8Text.decode(Array("café".utf8)) == "café")
    }

    @Test func `bytes that are not UTF-8 are not text`() {
        #expect(UTF8Text.decode([0xFF, 0x41, 0x42, 0x43, 0x44]) == nil)
        #expect(UTF8Text.decode([UInt8]()) == "")
    }
}
