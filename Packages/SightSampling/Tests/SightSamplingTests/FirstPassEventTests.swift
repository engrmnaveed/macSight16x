// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
@testable import SightSampling
import Testing

/// The event that tells each reader of processes that the first pass over the signatures is over (M2-29): last of the
/// look that ends it, right after the marker of an opening made later, and again after every resync.
struct FirstPassEventTests {
    /// A Mac on which `count` processes run, with a reader from before its first look.
    static func read(running count: Int, limit: Int = ProviderStream.openRecordLimit) -> (AskedMac, ProcessSubscriber) {
        var mac = AskedMac(running: count, limit: limit)
        let reader = ProcessSubscriber(1, in: &mac.driver)
        return (mac, reader)
    }

    static func summaries(_ reader: inout ProcessSubscriber, _ mac: inout AskedMac) -> [String] {
        reader.take(from: &mac.driver).map(\.summary)
    }

    @Test func `it is the last event of the look that reports the last signature, and is told once`() {
        var (mac, reader) = Self.read(running: 2)
        mac.look()
        #expect(Self.summaries(&reader, &mac) == ["resynchronized", "appeared 100", "appeared 101"])
        mac.look()
        #expect(Self.summaries(&reader, &mac) == ["changed 100", "changed 101", "first pass over"])
        #expect(reader.firstPassEnded == Fixture.at(1))
        mac.processes.removeLast()
        mac.look()
        mac.look()
        #expect(Self.summaries(&reader, &mac) == ["exited 101"])
        #expect(reader.audit.violations.isEmpty)
    }

    @Test func `a look with nothing else to tell says it too, and one before says nothing`() {
        var (mac, reader) = Self.read(running: 0)
        mac.look(fails: true)
        #expect(Self.summaries(&reader, &mac) == ["resynchronized"])
        mac.look()
        #expect(Self.summaries(&reader, &mac) == ["first pass over"])
        #expect(reader.firstPassEnded == mac.driver.core.state.lastCompletedLook)
        #expect(reader.audit.violations.isEmpty)
    }

    @Test func `a timeout ends the first pass without a change of signer`() {
        var (mac, reader) = Self.read(running: 1)
        mac.answers[AskedMac.key(0)] = .failed(.timedOut)
        mac.look()
        #expect(Self.summaries(&reader, &mac) == ["resynchronized", "appeared 100"])
        mac.look()
        #expect(Self.summaries(&reader, &mac) == ["first pass over"])
        #expect(reader.firstPassEnded == Fixture.at(1))
        mac.look()
        #expect(Self.summaries(&reader, &mac).isEmpty)
        #expect(reader.audit.violations.isEmpty)
    }

    @Test(arguments: [1, 31, 870])
    func `no reader is told before the last signature is in its stream`(count: Int) {
        var (mac, reader) = Self.read(running: count)
        var signed: Set<ProcessKey> = []
        while reader.firstPassEnded == nil, mac.looks < 100 {
            mac.look()
            for event in reader.take(from: &mac.driver) {
                if case let .changed(process) = event, process.signing.isKnown {
                    signed.insert(process.key)
                }
                if case .firstPassEnded = event {
                    #expect(signed.count == count && mac.isOver)
                }
            }
            #expect((reader.firstPassEnded != nil) == mac.isOver)
        }
        #expect(signed.count == count)
        #expect(reader.audit.violations.isEmpty)
    }

    @Test func `an opening made once it is over is followed by it, and one made before is not`() {
        var (mac, _) = Self.read(running: 1)
        mac.look()
        var early = ProcessSubscriber(2, in: &mac.driver)
        #expect(Self.summaries(&early, &mac) == ["appeared 100", "resynchronized"])
        mac.look()
        mac.look()
        var late = ProcessSubscriber(3, in: &mac.driver)
        #expect(Self.summaries(&late, &mac) == ["appeared 100", "resynchronized", "first pass over"])
        // At the moment the opening describes, not that of the look that ended it.
        #expect(late.firstPassEnded == Fixture.at(2) && early.firstPassEnded == nil)
        #expect(Self.summaries(&early, &mac) == ["changed 100", "first pass over"])
        #expect(early.firstPassEnded == Fixture.at(1))
        mac.processes.append(Fixture.facts(Fixture.key(900), program: "late"))
        mac.look()
        #expect(Self.summaries(&late, &mac) == ["appeared 900"])
        #expect(late.audit.violations.isEmpty && early.audit.violations.isEmpty)
    }

    @Test func `a reader that fell behind is told again after its resync, whether it was told before or not`() {
        // Three open at most, so a buffer of six: each look's news of three is more than the room left after two.
        var (mac, reader) = Self.read(running: 3, limit: 3)
        mac.look()
        reader.take(from: &mac.driver)
        // Not told yet: the look that ends the pass is among what it lost.
        mac.look()
        for program in ["second", "third"] {
            for index in 0 ..< 3 {
                mac.runAnother(index, program)
            }
            mac.look()
        }
        #expect(mac.isOver && mac.driver.core.timesFellBehind(1) == 1)
        let restated = ["appeared 100", "appeared 101", "appeared 102", "resynchronized", "first pass over"]
        #expect(Self.summaries(&reader, &mac) == ["gap subscriberFellBehind"] + restated)
        #expect(reader.firstPassEnded == mac.driver.core.state.latestMoment)
        // Told by now, and told again.
        for program in ["fourth", "fifth", "sixth"] {
            for index in 0 ..< 3 {
                mac.runAnother(index, program)
            }
            mac.look()
        }
        #expect(mac.driver.core.timesFellBehind(1) == 2)
        #expect(Self.summaries(&reader, &mac) == ["gap subscriberFellBehind"] + restated)
        #expect(reader.audit.violations.isEmpty)
    }

    @Test func `a reader that falls behind right after the marker is told after the next one`() {
        var (mac, reader) = Self.read(running: 3, limit: 3)
        for _ in 0 ..< 2 {
            mac.look()
            reader.take(from: &mac.driver)
        }
        func change(_ programs: [String]) {
            for program in programs {
                for index in 0 ..< 3 {
                    mac.runAnother(index, program)
                }
                mac.look()
            }
        }
        change(["second", "third", "fourth"])
        #expect(mac.driver.core.timesFellBehind(1) == 1)
        // The gap, three records and the marker, and no further.
        #expect(reader.take(5, from: &mac.driver).last == .resynchronized)
        change(["fifth", "sixth", "seventh"])
        #expect(mac.driver.core.timesFellBehind(1) == 2)
        #expect(reader.take(from: &mac.driver).map(\.summary).suffix(2) == ["resynchronized", "first pass over"])
        #expect(reader.audit.violations.isEmpty)
    }

    @Test func `with the open-record limit full, the opening and the resync with it still fit one buffer`() {
        var (mac, reader) = Self.read(running: 3, limit: 3)
        mac.look()
        mac.look()
        #expect(mac.isOver)
        reader.take(from: &mac.driver)
        let late = ProcessSubscriber(2, in: &mac.driver)
        #expect(mac.driver.core.timesFellBehind(late.id) == 0)
        for program in ["second", "third", "fourth"] {
            for index in 0 ..< 3 {
                mac.runAnother(index, program)
            }
            mac.look()
        }
        #expect(reader.take(1, from: &mac.driver).map(\.summary) == ["gap subscriberFellBehind"])
        // The gap, three records, the marker and this: the buffer's limit, one of them taken.
        #expect(mac.driver.core.pendingEvents(for: 1) == mac.driver.core.bufferLimit - 1)
        reader.take(from: &mac.driver)
        #expect(reader.audit.violations.isEmpty)
    }

    @Test(arguments: [1, 2, 3])
    func `the exits a resync carries leave it room in the buffer`(running: Int) {
        var (mac, reader) = Self.read(running: 3, limit: 3)
        for _ in 0 ..< 2 {
            mac.look()
            reader.take(from: &mac.driver)
        }
        #expect(mac.isOver)
        // The three it holds exit, and others take their place and go on to run one program after another.
        mac.processes = (0 ..< running).map { Fixture.facts(Fixture.key(Int32(200 + $0)), program: "other") }
        while mac.driver.core.timesFellBehind(1) == 0, mac.looks < 20 {
            mac.look()
            for index in 0 ..< running {
                mac.runAnother(index, "program-\(mac.looks)")
            }
        }
        let told = reader.take(from: &mac.driver)
        // The gap, those that run, as many exits as still fit, the marker and this.
        #expect(told.count == mac.driver.core.bufferLimit)
        #expect(told.count { $0.summary.hasPrefix("exited") } == 3 - running)
        #expect(told.last?.summary == "first pass over")
        #expect(reader.audit.violations.isEmpty)
    }
}
