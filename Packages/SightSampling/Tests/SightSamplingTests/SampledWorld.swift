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
    var signed: [ProcessKey: Int] = [:]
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
    /// The connection stream as a reader reads it, told of each look's moment once its events are in.
    var reader = SightingReader()
    /// When looks stopped at the cap on sockets, by the rule under test, and the looks that the plain one goes by.
    var lookLimit = LookLimit()
    var completed: [CompletedLook] = []

    // How often, in percent, each hard thing happens in this world.
    let refusals: Int
    let listFailures: Int
    let overruns: Int
    let sleeps: Int
    let attentionChanges: Int
    let timerDelays: Int

    init(seed: UInt64) {
        self.seed = seed
        var random = SeededGenerator(state: seed)
        limit = random.chance(40) ? 3 + random.below(10) : ProviderStream.openRecordLimit
        refusals = random.below(6)
        listFailures = random.below(5)
        overruns = random.below(8)
        sleeps = random.below(8)
        attentionChanges = 5 + random.below(20)
        timerDelays = random.below(30)
        self.random = random
        mac = SimulatedMac(seed: seed)
        let configuration = SamplingConfiguration(
            personUserID: Fixture.person,
            connectionIDBase: Fixture.idBase,
            openRecordLimit: limit
        )
        state = SamplingState(configuration: configuration)
        plain = PlainSampler(limit: configuration.openRecordLimit, person: Fixture.person)
        // The stream is audited as a subscriber that joined before the first look sees it.
        for event in state.processOpening() {
            processAudit.check(event)
        }
        for event in state.connectionOpening() {
            connectionAudit.check(event)
        }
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
        tryEarlyBeginNowAndThen()
        guard let start = scheduler.beginLook(at: .milliseconds(began)) else {
            mismatches.append("seed \(seed), look \(looks): a look at or after its due time was refused")
            return
        }
        let judgement = plainSchedule.begin(at: began)
        let plainReason = judgement.reason
        if GapRules.reason(for: start.causes) != plainReason {
            mismatches.append("seed \(seed), look \(looks): the schedule's cause differs from the plain rule")
        }
        checkSpan(start, judgement, began: began)
        note(start)
        let (found, exiting) = read()
        let moment = streamTime.moment(afterElapsed: start.elapsed)
        let tableBefore = state.table
        // Now and then a subscriber joins between two looks: its opening, then this look's events.
        let opening = random.chance(15) ? (state.processOpening(), state.connectionOpening()) : nil
        let outcome = state.look(at: moment, causes: start.causes, found: found)
        let expected = plain.look(at: moment, causes: Self.causes(plainReason), found: found, table: tableBefore)
        compare(outcome, expected)
        checkLookLimit(outcome, expected, began: began)
        check(outcome, at: moment)
        if outcome.isCompleted {
            reader.apply(outcome.connectionEvents)
            reader.latestLook = moment
            checkLastSightings()
        }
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
        checkNoReadAtOnce(began: began, interval: start.interval)
        for process in exiting {
            mac.exit(process)
        }
        mac.now = began + duration
        looks += 1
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
        var signing: [ProcessKey: SignatureReading] = [:]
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
            if random.chance(1) {
                // Two reads disagree, as for a zombie: this one says gone, though the process lives on.
                readings.append(ProcessReading(pid: pid, facts: .failure(.gone)))
                cases.insert("a reading says gone, the process lives on")
                continue
            }
            if random.chance(refusals) {
                readings.append(ProcessReading(pid: pid, facts: .failure(random.chance(70) ? .refused : .notSupported)))
                cases.insert("process could not be read")
                continue
            }
            readings.append(ProcessReading(pid: pid, facts: .success(facts(of: process))))
            signing[process.key] = signature(of: process)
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
            ownerUserID: ownerUserID(of: process),
            executablePath: random.chance(5) ? .unknown(.notReported) : .known(ObservedString(path)),
            programIdentifier: random.chance(3)
                ? .unknown(.notReported) : .known(SimulatedMac.identifier(process.program)),
            name: .known(ObservedString(SimulatedMac.name(process.program))),
            workingDirectory: workingDirectory
        )
    }

    /// The owner as the look reads it: now and then not known, and another account's after an exec into a program
    /// that runs as one.
    mutating func ownerUserID(of process: SimulatedMac.Process) -> Observed<UInt32> {
        if random.chance(2) {
            cases.insert("an owner could not be read")
            return .unknown(.notReported)
        }
        if process.owner != Fixture.person, mac.history[process.key]?.owners.contains(Fixture.person) == true {
            cases.insert("a process left the person's scope")
        }
        return .known(process.owner)
    }

    /// The signing queue's answer, read for the program the process ran then: after an exec it is stale, and the pass
    /// must not use it for the new program.
    mutating func signature(of process: SimulatedMac.Process) -> SignatureReading? {
        guard let program = signed[process.key] else { return nil }
        if program != process.program {
            cases.insert("a signature read for the program before an exec")
        }
        return SignatureReading(
            identity: SimulatedMac.signing(program),
            path: ObservedString(SimulatedMac.path(program))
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
            signed[process.key] = process.program
        }
    }
}

extension Duration {
    var milliseconds: Int64 {
        components.seconds * 1000 + components.attoseconds / 1_000_000_000_000_000
    }
}
