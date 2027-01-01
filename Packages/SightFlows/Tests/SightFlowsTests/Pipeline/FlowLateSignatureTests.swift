// SPDX-License-Identifier: Apache-2.0

@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// The signature is too late for the first record and too early for the list that will name it.
struct FlowLateSignatureTests {
    private static let short = BrowserList(bundlePaths: [ObservedString("/Applications/Other.app")], signatures: [])
    private static let long = short.union(MadeProcess.browsers)

    @Test func `a program every five seconds for ten minutes needs forty transactions`() {
        var bench = CoreBench(browsers: Self.short)
        bench.subscribe()
        bench.subscribeToSessions()
        for number in 1 ... 120 {
            let delay = Double(5 + number % 7)
            let program = MadeProcess(pid: Int32(number), signedAt: bench.now + delay)
            bench.add(program)
            let flow = MadeFlow(number, program, at: bench.now)
            bench.look(.appeared(flow.record()))
            bench.pass(1)
            bench.end(flow)
            bench.pass(4)
        }
        #expect(bench.sink.batches.count == 40)
        #expect(bench.sink.rows.count == 120)
        #expect(bench.sink.processes.values.count { $0.signing.isKnown } >= 117)
    }

    @Test func `an open connection tells its signature while the answer still waits on another`() throws {
        let program = MadeProcess.renamed(10, signedAt: 5)
        let flow = MadeFlow(1, program)
        var bench = CoreBench(browsers: Self.short)
        bench.add(program)
        bench.subscribe()
        bench.look(.appeared(flow.record()))
        bench.pass(1)
        bench.commit()
        var pending = try #require(program.answer(at: 5).answer)
        pending.awaitsSignature = true
        let answer = FlowAnswer(.answered(pending), [program.record(at: 5)], .answered(pending), of: program.key)
        #expect(!answer.isFinal)
        bench.core.take(answer, of: program.key, at: bench.moment)
        bench.takeSteps()
        #expect(bench.sink.processes[program.key]?.signing.isKnown == false)
        bench.commit()
        #expect(bench.sink.batches.last?.signatures.map(\.connection) == [flow.id])
        #expect(bench.sink.processes[program.key]?.signing.value == program.signing)
        #expect(bench.row(flow)?.attribution.joinFlags.contains(.provisional) == true)
    }

    private static func ended(_ limits: FlowLimits = FlowLimits()) -> (CoreBench, MadeFlow) {
        let copy = MadeProcess.renamed(10, signedAt: 5)
        let flow = MadeFlow(1, copy)
        var bench = CoreBench(browsers: short, limits: limits)
        bench.add(copy)
        bench.subscribe()
        bench.subscribeToSessions()
        bench.look(.appeared(flow.record()))
        bench.pass(1)
        bench.end(flow)
        bench.commit()
        #expect(bench.isFarEndKept(flow) == true)
        return (bench, flow)
    }

    @Test(arguments: [nil, .writeFailed, .refused] as [FlowSinkError?])
    func `a signature survives a full queue and a write that has to be tried again`(failure: FlowSinkError?) {
        var (bench, flow) = Self.ended(FlowLimits(queue: 4, batch: 4))
        bench.storeAnswers = false
        bench.add(.app(11))
        let other = MadeFlow(2, .app(11), at: bench.now)
        bench.look(.appeared(other.record()))
        bench.pass(1)
        for _ in 0 ..< 3 {
            bench.look(.updated(other.record(lastSeen: bench.now)))
        }
        #expect(bench.core.room == 0)
        bench.pass(6)
        bench.sink.failures = [failure]
        bench.answerStore()
        bench.pass(20)
        bench.quit()
        #expect(bench.isFarEndKept(flow) == true)
        _ = bench.sink.scrub(Self.long)
        #expect(bench.isFarEndKept(flow) == false)
        #expect(bench.isFarEndKept(other) == true)
        #expect(bench.core.counts.changesRefused == 0)
    }

    @Test func `a quit writes a late signature even when the process made no more connections`() {
        var (bench, flow) = Self.ended()
        bench.pass(6)
        bench.quit()
        bench.crash()
        bench.core.use(Self.long)
        bench.subscribe()
        #expect(bench.isFarEndKept(flow) == false)
    }

    @Test func `a signature that comes during an erase cannot bring a process back`() {
        var (bench, flow) = Self.ended()
        let copy = MadeProcess.renamed(10)
        #expect(bench.sink.processes[copy.key]?.signing.isKnown == false)
        bench.core.isBatchHeld = true
        bench.pass(6)
        #expect(bench.core.queue.items.contains { $0.isSignature })
        bench.core.streamEnded(.sampling)
        bench.sink.erase()
        bench.core.erase(at: bench.moment)
        bench.core.isBatchHeld = false
        bench.core.take(copy.answer(at: 10), of: copy.key, at: bench.moment)
        bench.subscribe()
        bench.commit()
        #expect(bench.row(flow) == nil)
        #expect(bench.sink.rows.isEmpty)
        #expect(bench.sink.processes.isEmpty)
        #expect(bench.sink.batches.allSatisfy { $0.signatures.isEmpty })
    }

    @Test(arguments: [false, true])
    func `a batch with just the late answer refused once is taken again`(split: Bool) {
        var (bench, flow) = Self.ended(FlowLimits(batch: 1))
        bench.core.isBatchHeld = true
        bench.pass(6)
        if split {
            bench.add(.app(11))
            bench.look(.appeared(MadeFlow(2, .app(11), at: bench.now).record()))
            bench.pass(1)
        }
        bench.sink.failures = [.refused]
        bench.core.isBatchHeld = false
        bench.commit()
        #expect(bench.sink.batches.flatMap(\.signatures).map(\.connection) == [flow.id])
        #expect(bench.core.counts.changesRefused == 0)
    }

    @Test func `the stop itself drains the late answer`() {
        var (bench, flow) = Self.ended()
        let copy = MadeProcess.renamed(10)
        bench.core.take(copy.answer(at: 10), of: copy.key, at: bench.moment)
        #expect(bench.sink.processes[copy.key]?.signing.isKnown == false)
        bench.quit()
        #expect(bench.sink.processes[copy.key]?.signing.value == copy.signing)
        _ = bench.sink.scrub(Self.long)
        #expect(bench.isFarEndKept(flow) == false)
    }

    @Test func `a longer list overtakes the first write and its late signature after a failure`() {
        var bench = CoreBench(browsers: Self.short)
        let process = MadeProcess.renamed(10, signedAt: 5)
        let flow = MadeFlow(1, process)
        bench.add(process)
        bench.subscribe()
        bench.look(.appeared(flow.record()))
        bench.pass(1)
        bench.end(flow)
        bench.storeAnswers = false
        bench.commit()
        bench.pass(6)
        #expect(bench.core.queue.items.contains { $0.isSignature })
        bench.sink.failures = [.writeFailed]
        bench.answerStore()
        bench.core.use(Self.long)
        bench.takeSteps()
        bench.commit()
        #expect(bench.isFarEndKept(flow) == false)
        #expect(bench.sink.processes[process.key]?.signing.value == process.signing)
        #expect(bench.sink.refusals.isEmpty)
    }

    @Test func `at the bound the last two answers are still told`() {
        var bench = CoreBench(browsers: Self.short, limits: FlowLimits(ended: 2))
        bench.subscribe()
        let flows = (1 ... 3).map { number in
            var process = MadeProcess.renamed(Int32(10 + number), signedAt: 5)
            process.path += String(number)
            bench.add(process)
            return MadeFlow(number, process)
        }
        for flow in flows {
            bench.look(.appeared(flow.record()))
        }
        bench.pass(1)
        for flow in flows {
            bench.end(flow)
        }
        bench.commit()
        #expect(bench.core.counts.farEndsUnsettled.roomLimit == 1)
        bench.pass(6)
        bench.commit()
        bench.core.use(Self.long)
        bench.takeSteps()
        #expect(flows.map { bench.isFarEndKept($0) } == [true, false, false])
    }

    @Test func `the last check for an exit can be the first to read the program`() {
        var bench = CoreBench(browsers: Self.short)
        var process = MadeProcess.renamed(10, signedAt: 15.2)
        process.knownAt = process.signedAt
        let flow = MadeFlow(1, process)
        bench.add(process)
        bench.subscribe()
        bench.look(.appeared(flow.record()))
        bench.pass(1)
        bench.end(flow)
        bench.pass(14)
        bench.commit()
        #expect(bench.isFarEndKept(flow) == false)
        #expect(bench.sink.processes[process.key]?.signing.isKnown == false)
        bench.pass(1)
        #expect(bench.sink.processes[process.key]?.signing.isKnown == false)
        bench.pass(14)
        #expect(bench.sink.processes[process.key]?.signing.value == process.signing)
        #expect(bench.isFarEndKept(flow) == false)
    }
}

extension FlowLateSignatureTests {
    /// The first program is always read before exec. The second can be a copy of it or another program, by its
    /// path or by its signature alone. The expected places follow directly from those choices.
    @Test(arguments: UInt64(0) ..< 240)
    func `made up runs of two programs per process`(seed: UInt64) {
        var random = SeededGenerator(seed: seed)
        var bench = CoreBench(browsers: Self.short)
        bench.subscribe()
        bench.subscribeToSessions()
        var expected: [(MadeFlow, Bool)] = []
        for index in 0 ..< 4 {
            let pid = Int32(100 + index)
            let browser = Bool.random(using: &random)
            let samePath = Bool.random(using: &random)
            let sameSigner = Bool.random(using: &random)
            var first = browser ? MadeProcess.renamed(pid) : MadeProcess(pid: pid)
            first.path += String(index)
            var second = first
            if !samePath {
                second.path += "-other"
            }
            if !sameSigner {
                second.signing = browser ? MadeProcess(pid: pid).signing : MadeProcess.helper(pid).signing
            }
            for (turn, original) in [first, second].enumerated() {
                var program = original
                let delay = Double(Int.random(in: 0 ... 5, using: &random))
                program.signedAt = bench.now + delay
                bench.add(program)
                let flow = MadeFlow(index * 2 + turn + 1, program, at: bench.now)
                bench.look(.appeared(flow.record()))
                bench.pass(1)
                bench.end(flow)
                bench.commit()
                bench.pass(6)
                bench.commit()
                #expect(bench.sink.processes[program.key]?.signing.value == first.signing)
                let matches = turn == 0 || (samePath && sameSigner)
                #expect(bench.isFarEndKept(flow) == matches)
                expected.append((flow, matches && !browser))
                if Bool.random(using: &random) {
                    bench.quit()
                    bench.crash()
                    bench.subscribe()
                    bench.subscribeToSessions()
                }
            }
        }
        bench.core.use(Self.long)
        bench.takeSteps()
        bench.quit()
        #expect(bench.sink.refusals.isEmpty)
        for (flow, kept) in expected {
            #expect(bench.isFarEndKept(flow) == kept)
        }
    }
}
