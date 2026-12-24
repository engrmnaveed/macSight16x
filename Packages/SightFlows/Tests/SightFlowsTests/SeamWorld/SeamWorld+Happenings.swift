// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import SightNet

/// What happens in a world: to its processes, to their connections, and to the lists.
extension SeamWorld {
    // MARK: - Processes

    mutating func startProcess(isOpening: Bool = false) {
        let parents = order.filter { processes[$0]?.isRunning == true && processes[$0]?.isReported == true }
        guard parents.count < 30 else { return }
        let parent = random.oneIn(5) ? nil : parents.randomElement(using: &random)
        let now = bench.now
        let made = SeamProcess(
            pid: Int32(200 + order.count),
            randomProgram(),
            in: parent,
            at: now,
            reported: isOpening ? now : now + (random.oneIn(3) ? random.seconds(0 ... 5) : 0),
            signed: randomSigning()
        )
        processes[made.key] = made
        order.append(made.key)
    }

    /// Half of them tools, since those are what connects for others.
    private mutating func randomProgram(besides path: String? = nil) -> SeamProgram {
        let program = random.oneIn(2) ? [.shell, .tool].randomElement(using: &random) : SeamProgram.allCases
            .randomElement(using: &random)
        guard let program, program.path != path else { return path == SeamProgram.tool.path ? .shell : .tool }
        return program
    }

    /// When the signature of a program that starts now is read; `nil` when it never is.
    private mutating func randomSigning() -> Double? {
        switch Int.random(in: 0 ..< 12, using: &random) {
        case 0: nil
        case 1 ... 5: bench.now + random.seconds(0 ... 30)
        default: bench.now
        }
    }

    /// The provider looks: what it finds new, what it read since, and of some that they run another program or are
    /// gone. A parent comes before its children.
    mutating func look(isBusy: Bool = false) {
        for key in order {
            let mayChange = isBusy && processes[key]?.isRunning == true && processes[key]?.isReported == true
            if mayChange, random.oneIn(50) {
                (processes[key]?.exit(at: bench.now)).map { send($0) }
                workOut(key, .exit)
                continue
            }
            var found: (event: ProcessEvent, news: SeamProcess.News)?
            if mayChange, random.oneIn(60) {
                let program = randomProgram(besides: processes[key]?.runs.last?.program.path)
                let signed = randomSigning()
                found = processes[key]?.exec(program, at: bench.now, signed: signed)
            } else {
                found = processes[key]?.look(at: bench.now)
            }
            (found?.event).map { send($0) }
            workOut(key, found?.news)
        }
    }

    /// The provider fell behind: some exited in the gap, and the rest are told as they stand.
    mutating func resync() {
        guard let gap = ObservationGap(
            from: CoreBench.streamTime(lastMoment), to: CoreBench.streamTime(bench.now), reason: .subscriberFellBehind
        ) else { return }
        resyncs += 1
        send(.gap(gap))
        for key in order where processes[key]?.isRunning == true && processes[key]?.isReported == true {
            if random.oneIn(20) {
                _ = processes[key]?.exit(at: bench.now)
                workOut(key, .exit)
            } else if let found = processes[key]?.restated(at: bench.now) {
                send(found.event)
                workOut(key, found.news)
            }
        }
        send(.resynchronized)
    }

    /// Works out whose session a process is in now, after the one that started it.
    private mutating func workOut(_ key: ProcessKey, _ news: SeamProcess.News?) {
        let parent = processes[key]?.parent.flatMap { processes[$0] }
        processes[key]?.workOut(known, under: parent, at: bench.now, news)
    }

    mutating func send(_ event: ProcessEvent) {
        audit.check(event)
        bench.seam?.apply(event)
        lastMoment = bench.now
    }

    // MARK: - Connections

    mutating func lookAtFlows() {
        guard bench.core.canRead(.sampling) else { return }
        for id in openFlows {
            lookAt(id)
        }
        openFlows.removeAll { flows[$0]?.isOver == true }
        for key in order where processes[key]?.isRunning == true && random.oneIn(8) {
            var made = MadeFlow(flows.count + 1, nil, at: bench.now)
            made.process = key
            flows[made.id] = Flow(flow: made, process: key, opened: bench.now)
            openFlows.append(made.id)
            tell(.appeared(made.record()))
        }
        tell(.lookedAt(CoreBench.streamTime(bench.now)))
    }

    private mutating func lookAt(_ id: ConnectionID) {
        guard var flow = flows[id] else { return }
        if processes[flow.process]?.isRunning != true || random.oneIn(12) {
            flow.isOver = true
            tell(.ended(flow.flow.record(end: bench.now)))
        } else if random.oneIn(8) {
            flow.isSighted.toggle()
            tell(.updated(flow.flow.record(lastSeen: bench.now, sighted: flow.isSighted)))
        }
        flows[id] = flow
    }

    private mutating func tell(_ event: ConnectionEvent) {
        flowAudit.check(event)
        bench.send(event)
    }

    // MARK: - The lists

    /// A step of a change of the lists, as `FlowPipeline.change(to:agents:recognizing:)` has them.
    enum Change {
        case both(SeamList), recognizer(SeamKnowledge), alone(SeamList)
    }

    /// Goes on with a change under way, one step at a time and with other things in between, or begins one.
    mutating func goOnChanging() throws {
        if !change.isEmpty {
            if random.oneIn(2) {
                try takeChange()
            }
        } else if hasChanges, random.oneIn(25) {
            changes += 1
            var next = known
            var newList = list
            switch Int.random(in: 0 ..< 3, using: &random) {
            case 0: next.isSecondRegistry = true
            case 1: next.told.formSymmetricDifference([SeamProgram.mayBeTold.randomElement(using: &random) ?? .plain])
            default: newList.opensMoreLinks.toggle()
            }
            newList.isSecondRegistry = next.isSecondRegistry
            change = [.both(newList), .recognizer(next), .alone(newList)]
            try takeChange()
        }
    }

    mutating func takeChange() throws {
        switch change.removeFirst() {
        case let .both(other):
            list = list.with(other)
            try bench.core.use(list.browsers())
        case let .recognizer(next):
            // One that recognizes the same is no news to the engine.
            guard next != known else { return }
            known = next
            try bench.seam?.replaceRecognizer(next.recognizer())
            for key in order {
                workOut(key, .change)
            }
        case let .alone(other):
            list = other
            try bench.core.use(list.browsers())
        }
    }
}
