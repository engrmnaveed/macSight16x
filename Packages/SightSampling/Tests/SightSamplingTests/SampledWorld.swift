// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import SightNet
import SightSampling

/// One generated world run through the scheduler, the pass, the plain rules and both audits, look by look.
struct SampledWorld {
    let seed: UInt64
    let limit: Int
    var mac: SimulatedMac
    var random: SeededGenerator
    var scheduler = LookScheduler()
    var state: SamplingState
    var plain: PlainSampler
    /// The schedule's rule written plainly, fed the same log, to judge each look's lateness on its own.
    var plainSchedule = PlainSchedule()
    /// What each seam asked for last, combined here without the scheduler.
    var connectionAttention = Attention.background
    var processAttention = Attention.background
    var overranLast = false
    var processAudit = ProcessStreamAudit(capabilities: .sampling, personUserID: Fixture.person)
    var connectionAudit = ConnectionStreamAudit(capabilities: .sampling)
    let streamTime = StreamTime(base: Fixture.start, origin: .zero)
    /// The program each process's signature was read for, as a signing queue would have it.
    var signed: [ProcessKey: String] = [:]
    var mismatches: [String] = []
    /// What both audits found in the streams of subscribers that joined between two looks.
    var lateSubscribers: [String] = []
    var madeUp: [String] = []
    var cases: Set<String> = []
    var looks = 0
    var lastInterval: Duration?
    /// Every pid the process stream reported, with the key it last went to.
    var reportedPIDs: [Int32: ProcessKey] = [:]
    /// Every process event the world's stream carried, to read when a property fails for its seed.
    var processLog: [ProcessEvent] = []
    /// The path each process was last reported with.
    var reportedPaths: [ProcessKey: Observed<ObservedString>] = [:]

    // How often, in percent, each hard thing happens in this world.
    let refusals: Int
    let listFailures: Int
    let overruns: Int
    let sleeps: Int
    let attentionChanges: Int

    init(seed: UInt64) {
        self.seed = seed
        var random = SeededGenerator(state: seed)
        limit = random.chance(40) ? 3 + random.below(10) : ProviderStream.openRecordLimit
        refusals = random.below(6)
        listFailures = random.below(5)
        overruns = random.below(8)
        sleeps = random.below(8)
        attentionChanges = 5 + random.below(20)
        self.random = random
        mac = SimulatedMac(seed: seed)
        let configuration = SamplingConfiguration(
            personUserID: Fixture.person,
            connectionIDBase: Fixture.idBase,
            openRecordLimit: limit
        )
        state = SamplingState(configuration: configuration)
        plain = PlainSampler(limit: limit, person: Fixture.person)
        for _ in 0 ..< 40 {
            lookOnce()
        }
        cases.formUnion(mac.cases)
    }

    var violations: [String] {
        processAudit.violations.map { "process event \($0.index): \($0.rule)" }
            + connectionAudit.violations.map { "connection event \($0.index): \($0.rule)" }
    }

    mutating func lookOnce() {
        // Right after the look before, which may have overrun.
        changeAttention(at: mac.now, place: overranLast ? "right after an overrun" : "right after a look")
        switchOffNowAndThen()
        guard let began = awaitLook() else { return }
        mac.advance(to: began, busy: true)
        let start = scheduler.beginLook(at: .milliseconds(began))
        let plainReason = plainSchedule.begin(at: began)
        if GapRules.reason(for: start.causes) != plainReason {
            mismatches.append("seed \(seed), look \(looks): the schedule's cause differs from the plain rule")
        }
        note(start)
        let (found, exiting) = read()
        let moment = streamTime.moment(afterElapsed: start.elapsed)
        let tableBefore = state.table
        // Now and then a subscriber joins between two looks: its opening, then this look's events.
        let opening = random.chance(15) ? (state.processOpening(), state.connectionOpening()) : nil
        let outcome = state.look(at: moment, causes: start.causes, found: found)
        let expected = plain.look(at: moment, causes: Self.causes(plainReason), found: found, table: tableBefore)
        compare(outcome, expected)
        check(outcome, at: moment)
        if let opening {
            checkLateSubscriber(opening.0 + outcome.processEvents, opening.1 + outcome.connectionEvents)
        }
        signQueued()
        let duration = random.chance(overruns)
            ? start.interval.milliseconds * Int64(2 + random.below(2))
            : Int64(5 + random.below(60))
        // Attention may change while the look runs, an overrun included.
        if random.chance(attentionChanges) {
            changeAttention(at: began + Int64(random.below(Int(duration))), place: "during a look")
        }
        scheduler.endLook(at: .milliseconds(began + duration))
        overranLast = duration > start.interval.milliseconds
        plainSchedule.end(at: began + duration)
        for process in exiting {
            mac.exit(process)
        }
        mac.now = began + duration
        looks += 1
    }

    /// When the next look begins: at its slot, give or take, or after a sleep; attention may change on the way.
    mutating func awaitLook() -> Int64? {
        guard let due = scheduler.nextDue() else { return nil }
        var began: Int64
        if random.chance(sleeps) {
            // Asleep past the slot; on waking, attention may change at once, and the look follows.
            let wake = due.milliseconds + 2000 + Int64(random.below(120_000))
            mac.advance(to: wake, busy: true)
            changeAttention(at: wake, place: "on waking")
            began = max(wake + 1, scheduler.nextDue()?.milliseconds ?? wake)
        } else {
            // Awake: attention may change while the look is awaited, and the look comes at its slot.
            began = due.milliseconds
            if random.chance(attentionChanges) {
                let change = mac.now + Int64(random.below(Int(max(1, due.milliseconds - mac.now + 1))))
                mac.advance(to: change, busy: true)
                changeAttention(at: change, place: "while the look is awaited")
                began = max(change, scheduler.nextDue()?.milliseconds ?? change)
            }
            began += Int64(random.below(150))
        }
        return began
    }

    /// The causes a plain reason stands for.
    static func causes(_ reason: GapReason?) -> SpanCauses {
        switch reason {
        case .switchedOff: .switchedOff
        case .fellBehind: .overran
        case .notRunning: .wokeLate
        default: []
        }
    }

    /// Now and then one of the seams asks for something else at `time`.
    mutating func changeAttention(at time: Int64, place: String) {
        guard random.chance(attentionChanges) else { return }
        let attention = Attention(isWatched: random.chance(50), focus: random.chance(30) ? [Fixture.key(9)] : [])
        if random.chance(50) {
            connectionAttention = attention
            scheduler.setConnectionAttention(attention, at: .milliseconds(time))
        } else {
            processAttention = attention
            scheduler.setProcessAttention(attention, at: .milliseconds(time))
        }
        let interval = (connectionAttention.isWatched || processAttention.isWatched) ? 1000 : 5000
        plainSchedule.changed(at: time, interval: Int64(interval))
        cases.insert("attention changed \(place)")
    }

    mutating func switchOffNowAndThen() {
        guard random.chance(2) else { return }
        scheduler.switchOff()
        mac.advance(to: mac.now + 3000 + Int64(random.below(60000)), busy: false)
        scheduler.switchOn(at: .milliseconds(mac.now))
        plainSchedule.switchedOn(at: mac.now)
        cases.insert("switched off and on")
    }

    mutating func note(_ start: LookStart) {
        if let lastInterval, lastInterval != start.interval {
            cases.insert("attention changed the interval")
        }
        lastInterval = start.interval
        if start.causes.contains(.overran) {
            cases.insert("look overran")
        }
        if start.causes.contains(.wokeLate) {
            cases.insert("woke late")
        }
    }

    /// What a look reads of the world, with what goes wrong while it reads, and the processes that exit during it.
    mutating func read() -> (LookFindings, [SimulatedMac.Process]) {
        if random.chance(listFailures) {
            cases.insert("process list failed")
            return (LookFindings(processes: .failure(.refused), signing: [:], sockets: [:]), [])
        }
        var readings: [ProcessReading] = []
        var sockets: [ProcessKey: SocketsReading] = [:]
        var signing: [ProcessKey: SigningIdentity] = [:]
        var exiting: [SimulatedMac.Process] = []
        for pid in mac.alive.keys.sorted().shuffled(using: &random) {
            guard let process = mac.alive[pid] else { continue }
            var socketsGone = false
            if random.chance(3) {
                exiting.append(process)
                cases.insert("exits while the look reads it")
                if random.chance(50) {
                    readings.append(ProcessReading(pid: pid, facts: .failure(.gone)))
                    continue
                }
                socketsGone = true
            }
            if random.chance(refusals) {
                readings.append(ProcessReading(pid: pid, facts: .failure(random.chance(70) ? .refused : .notSupported)))
                cases.insert("process could not be read")
                continue
            }
            readings.append(ProcessReading(pid: pid, facts: .success(facts(of: process))))
            let program = SimulatedMac.path(process.program)
            if signed[process.key] == program {
                signing[process.key] = SimulatedMac.signing(process.program)
            }
            if process.owner == Fixture.person {
                sockets[process.key] = socketsReading(of: process, gone: socketsGone)
            }
        }
        var complete = true
        if random.chance(3), readings.count > 2 {
            readings.removeLast(1 + random.below(readings.count / 2))
            complete = false
            cases.insert("process list stopped at its cap")
        }
        let list = ProcessList(processes: readings, isComplete: complete)
        return (LookFindings(processes: .success(list), signing: signing, sockets: sockets), exiting)
    }

    mutating func facts(of process: SimulatedMac.Process) -> ProcessFacts {
        let path = SimulatedMac.path(process.program)
        let ownedByPerson = process.owner == Fixture.person
        // The parent is not reported when it exited while the look read the parent's key.
        let parent: Observed<ProcessKey> = random.chance(3) ? .unknown(.notReported) : .known(process.parent)
        // A reader may say more than the table covers about another account's process: the pass holds it back.
        let folder = ObservedString(SimulatedMac.folders[process.folder])
        let workingDirectory: Observed<ObservedString> = ownedByPerson || random.chance(50)
            ? .known(folder) : .unknown(.notCovered)
        return ProcessFacts(
            key: process.key,
            parent: parent,
            ownerUserID: .known(process.owner),
            executablePath: random.chance(2) ? .unknown(.notReported) : .known(ObservedString(path)),
            name: .known(ObservedString(SimulatedMac.programs[process.program])),
            workingDirectory: workingDirectory
        )
    }

    /// What the look reads of one of the person's processes' sockets: whole, refused, cut at a cap, or not at all.
    mutating func socketsReading(of process: SimulatedMac.Process, gone: Bool) -> SocketsReading? {
        if gone {
            return .failed(.gone)
        }
        let all = process.sockets.compactMap { handle in
            mac.sockets[handle].map {
                SocketReading(handle: SocketHandle(handle), transport: $0.transport, local: $0.local, state: $0.state)
            }
        }.shuffled(using: &random)
        let roll = random.below(100)
        if roll < refusals {
            cases.insert("sockets could not be read")
            return .failed(random.chance(70) ? .refused : .notSupported)
        }
        if roll < refusals + 2 {
            cases.insert("sockets cut at a cap")
            return .stoppedAtCap(Array(all.prefix(all.count / 2)))
        }
        if roll < refusals + 4 {
            cases.insert("sockets not read")
            return random.chance(50) ? .notRead : nil
        }
        return .complete(all)
    }

    /// The signing queue reads about half the processes after each look, for the program each runs then.
    mutating func signQueued() {
        for pid in mac.alive.keys.sorted() {
            guard let process = mac.alive[pid], random.chance(50) else { continue }
            signed[process.key] = SimulatedMac.path(process.program)
        }
    }
}

extension Duration {
    var milliseconds: Int64 {
        components.seconds * 1000 + components.attoseconds / 1_000_000_000_000_000
    }
}
