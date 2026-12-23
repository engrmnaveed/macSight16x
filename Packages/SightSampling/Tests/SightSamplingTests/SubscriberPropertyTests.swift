// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightSampling
import Testing

/// A made-up Mac of the person's processes, forking, running other programs, exiting and opening and closing
/// connections, looked at through a `SamplingCore` with a small open-record limit, by subscribers that read at their
/// own
/// pace: one that keeps up, ones that read a few events a look, and ones that join late or stop for a while. Every
/// value
/// is invented, drawn from the seed each failure names.
struct SubscriberWorld {
    struct Process {
        var parent: ProcessKey
        var program: Int
        var sockets: Set<UInt64>
    }

    struct Reader {
        var connections: ConnectionSubscriber
        var processes: ProcessSubscriber
        /// How many events of each stream it takes after a look; `nil` for all.
        var appetite: Int?
        var pausedUntil = 0
    }

    let seed: UInt64
    let limit: Int
    var random: SeededGenerator
    var driver: CoreDriver
    var alive: [ProcessKey: Process] = [:]
    var readers: [Reader] = []
    var nextPID: Int32 = 100
    var nextHandle: UInt64 = 1
    var problems: [String] = []
    var cases: Set<String> = []
    /// When the provider ended each connection, from the looks' own events.
    var ends: [ConnectionID: Date] = [:]

    init(seed: UInt64, looks: Int = 50) {
        self.seed = seed
        var random = SeededGenerator(state: seed)
        limit = 2 + random.below(9)
        self.random = random
        driver = CoreDriver(limit: limit)
        join(appetite: nil)
        join(appetite: 1 + self.random.below(4))
        for look in 0 ..< looks {
            if look == 10 {
                join(appetite: self.random.below(3))
            }
            change()
            lookOnce(look)
        }
        for index in readers.indices {
            drain(index, at: looks)
        }
    }

    mutating func join(appetite: Int?) {
        let id = UInt64(readers.count * 2)
        readers.append(Reader(
            connections: ConnectionSubscriber(id, in: &driver),
            processes: ProcessSubscriber(id + 1, in: &driver),
            appetite: appetite
        ))
    }

    /// The made-up Mac changes between two looks.
    mutating func change() {
        for _ in 0 ..< random.below(4) {
            let parent = alive.keys.sorted { $0.pid < $1.pid }.randomElement(using: &random) ?? Fixture.launchd
            let key = Fixture.key(nextPID, started: Int64(nextPID))
            nextPID += 1
            alive[key] = Process(parent: random.chance(70) ? parent : Fixture.launchd, program: 0, sockets: [])
        }
        for key in alive.keys.sorted(by: { $0.pid < $1.pid }) {
            if random.chance(8) {
                alive[key] = nil
                continue
            }
            if random.chance(5) {
                alive[key]?.program += 1
            }
            if random.chance(30) {
                alive[key]?.sockets.insert(nextHandle)
                nextHandle += 1
            }
            if let socket = alive[key]?.sockets.min(), random.chance(25) {
                alive[key]?.sockets.remove(socket)
            }
        }
    }

    mutating func lookOnce(_ look: Int) {
        var facts: [ProcessFacts] = []
        var sockets: [ProcessKey: SocketsReading] = [:]
        for (key, process) in alive.sorted(by: { $0.key.pid < $1.key.pid }) {
            let parent = process.parent == Fixture.launchd || alive[process.parent] != nil ? process.parent : nil
            facts.append(Fixture.facts(key, parent: parent, program: "example-\(process.program)"))
            // Now and then a process's sockets are refused: its connections are no longer sighted until read again.
            sockets[key] = random.chance(8) ? .failed(.refused) : .complete(process.sockets.sorted().map { handle in
                Fixture.connected(handle, local: UInt16(1024 + handle % 60000), to: Fixture.remote(UInt8(handle % 250)))
            })
        }
        let completion = driver.look(at: Double(look) * 5, facts, sockets: sockets)
        for case let .ended(record) in completion?.outcome.connectionEvents ?? [] {
            ends[record.id] = record.end?.time
        }
        for index in readers.indices {
            read(index, at: look)
        }
    }

    mutating func read(_ index: Int, at look: Int) {
        var reader = readers[index]
        defer { readers[index] = reader }
        for id in [reader.connections.id, reader.processes.id]
            where driver.core.pendingEvents(for: id) > driver.core.bufferLimit
        {
            problems.append("seed \(seed), look \(look): a buffer held more than its limit")
        }
        if reader.appetite != nil, look < reader.pausedUntil {
            return
        }
        if reader.appetite != nil, random.chance(10) {
            reader.pausedUntil = look + 1 + random.below(6)
            return
        }
        let wasInResync = reader.connections.resyncing != nil
        let taken = reader.connections.take(reader.appetite ?? .max, from: &driver)
        if wasInResync, taken.contains(where: \.isFallBehindGap) {
            cases.insert("fell behind again during a resync")
        }
        if taken.contains(where: \.isFallBehindGap) {
            cases.insert("a subscriber fell behind")
        }
        for event in taken {
            switch event {
            case let .updated(record) where record.sighted == false:
                cases.insert("a connection no longer sighted")
            case let .appeared(record) where record.sighted == false:
                // Only a run, the opening or a resync, restates a connection that is not sighted.
                cases.insert("a run restated a connection not sighted")
            default:
                break
            }
        }
        reader.processes.take(reader.appetite ?? .max, from: &driver)
        check(reader, at: look)
    }

    mutating func drain(_ index: Int, at look: Int) {
        readers[index].connections.take(from: &driver)
        readers[index].processes.take(from: &driver)
        check(readers[index], at: look)
        var connections = readers[index].connections.audit
        var processes = readers[index].processes.audit
        if connections.finish() != nil || processes.finish() != nil {
            problems.append("seed \(seed): a drained stream was left inside a run")
        }
    }

    /// A reader's latest look, from its own stream, is never a look that had already ended a connection it still
    /// holds; the latest look in the capabilities, which a lagging reader must not use, often is.
    mutating func checkLatestLook(_ reader: Reader, at look: Int) {
        guard reader.connections.resyncing == nil else { return }
        let capabilities = driver.core.connectionCapabilities.latestLook
        for id in reader.connections.held {
            guard let end = ends[id] else { continue }
            if let told = reader.connections.latestLook, told >= end {
                problems.append("seed \(seed), look \(look): a reader credited a look to a connection it had ended")
            }
            if case let .known(polled) = capabilities, polled >= end {
                cases.insert("a lagging reader would credit a polled look to a connection it ended")
            }
        }
    }

    /// A subscriber that has taken everything holds exactly what the provider holds open, and its streams keep the
    /// contract.
    mutating func check(_ reader: Reader, at look: Int) {
        checkLatestLook(reader, at: look)
        if let violation = reader.connections.audit.violations.first {
            problems.append("seed \(seed), look \(look): connection event \(violation.index): \(violation.rule)")
        }
        if let violation = reader.processes.audit.violations.first {
            problems.append("seed \(seed), look \(look): process event \(violation.index): \(violation.rule)")
        }
        if !driver.core.hasEvent(for: reader.connections.id), reader.connections.resyncing == nil,
           reader.connections.held != Set(driver.core.state.openConnections.map(\.id))
        {
            problems.append("seed \(seed), look \(look): a drained subscriber's connections differ from the provider's")
        }
        if !driver.core.hasEvent(for: reader.processes.id), reader.processes.resyncing == nil,
           reader.processes.held != Set(driver.core.state.runningProcesses.map(\.key))
        {
            problems.append("seed \(seed), look \(look): a drained subscriber's processes differ from the provider's")
        }
        // The buffer itself counts no more than the subscriber holds: what it keeps for a subscriber stays bounded.
        for (id, held) in [(reader.connections.id, reader.connections.held.count), (
            reader.processes.id,
            reader
                .processes.held.count
        )]
            where !driver.core.hasEvent(for: id) && driver.core.heldRecords(for: id) != held
        {
            problems.append("seed \(seed), look \(look): a buffer counts other records held than its subscriber holds")
        }
    }
}

extension ConnectionEvent {
    var isFallBehindGap: Bool {
        if case let .gap(gap) = self {
            return gap.reason == .subscriberFellBehind
        }
        return false
    }
}

/// Generated worlds read by subscribers at their own pace. Each world is drawn from a seed, which every failure names.
@Suite("Subscribers on generated worlds", .hangCeiling)
struct SubscriberPropertyTests {
    static let seeds: Range<UInt64> = 0 ..< 150
    static let worlds = makeWorlds(seeds) { SubscriberWorld(seed: $0) }

    @Test func `each stream keeps the contract, stays bounded, and once drained holds what the provider holds`(
    ) async throws {
        let problems = try #require(await value(of: Self.worlds)).flatMap(\.problems)
        #expect(problems.isEmpty, "\(problems.count): \(problems.prefix(5))")
    }

    @Test func `the worlds reach the hard cases`() async throws {
        var reached: [String: Int] = [:]
        for world in try #require(await value(of: Self.worlds)) {
            for name in world.cases {
                reached[name, default: 0] += 1
            }
        }
        let needed = [
            "a subscriber fell behind", "fell behind again during a resync", "a connection no longer sighted",
            "a run restated a connection not sighted",
            "a lagging reader would credit a polled look to a connection it ended",
        ]
        for name in needed {
            #expect(reached[name, default: 0] >= 5, "\(name): \(reached[name, default: 0]) of \(Self.seeds.count)")
        }
    }
}
