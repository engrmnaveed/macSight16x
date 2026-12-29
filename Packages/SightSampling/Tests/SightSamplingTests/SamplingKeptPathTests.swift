// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
@testable import SightSampling
import Testing

/// The path of a program whose file is gone, which the system no longer gives: kept while nothing read says that the
/// process runs another program, and never past that.
struct SamplingKeptPathTests {
    static let tool = Fixture.key(101, started: 11)
    static let build = UUID(uuidString: "5A3F0000-0000-4000-8000-0000000000A1")!
    static let otherBuild = UUID(uuidString: "5A3F0000-0000-4000-8000-0000000000B2")!
    static let signature = Fixture.signing("tool")

    /// What a look reads of the tool: its program's path, or none for a file that is gone.
    static func read(
        _ program: String?,
        name: String? = "example-tool",
        identifier: UUID? = build,
        key: ProcessKey = tool
    ) -> ProcessFacts {
        var facts = Fixture.facts(key)
        facts.executablePath = program.map(Fixture.path) ?? .unknown(.notReported)
        facts.name = name.map { .known(ObservedString($0)) } ?? .unknown(.notReported)
        facts.programIdentifier = identifier.map { .known($0) } ?? .unknown(.notReported)
        return facts
    }

    /// A look that finds these processes, the tool's signature read for the path it first ran from.
    static func found(_ facts: ProcessFacts...) -> LookFindings {
        var found = Fixture.findings(facts)
        found.signing = [
            tool: SignatureReading(identity: signature, path: ObservedString("/opt/example/bin/example-tool")),
        ]
        return found
    }

    static func record(_ run: Run, _ key: ProcessKey = tool) -> ObservedProcess? {
        run.state.runningProcesses.first { $0.key == key }
    }

    /// What a later read says, beside a path the system does not give, that may be another program.
    enum Doubt: String, CaseIterable {
        case anotherName, anotherIdentifier, noName, noIdentifier

        var read: ProcessFacts {
            switch self {
            case .anotherName: SamplingKeptPathTests.read(nil, name: "example-other")
            case .anotherIdentifier: SamplingKeptPathTests.read(nil, identifier: otherBuild)
            case .noName: SamplingKeptPathTests.read(nil, name: nil)
            case .noIdentifier: SamplingKeptPathTests.read(nil, identifier: nil)
            }
        }
    }

    @Test func `a program whose file is gone keeps its path and its signature, look after look, with no event`() {
        var run = Run()
        run.look(0, Self.found(Self.read("example-tool")))
        for look in 1 ... 5 {
            #expect(run.look(Double(5 * look), Self.found(Self.read(nil))).processEvents.isEmpty)
            #expect(Self.record(run)?.executablePath == Fixture.path("example-tool"))
            #expect(Self.record(run)?.signing == .known(Self.signature))
            #expect(Self.record(run)?.lastSeen == Fixture.at(Double(5 * look)))
        }
        #expect(run.violations.isEmpty)
    }

    @Test(arguments: Doubt.allCases)
    func `a process that may run another program keeps neither path nor signature, nor gets them back`(doubt: Doubt) {
        var run = Run()
        run.look(0, Self.found(Self.read("example-tool")))
        #expect(run.look(5, Self.found(doubt.read)).processEvents.map(\.summary) == ["changed 101"])
        #expect(Self.record(run)?.executablePath == .unknown(.notReported))
        #expect(Self.record(run)?.signing == .unknown(.notReported))
        run.look(10, Self.found(Self.read(nil)))
        #expect(Self.record(run)?.executablePath == .unknown(.notReported))
        #expect(run.violations.isEmpty)
    }

    @Test func `a path read with no identifier beside it is not kept`() {
        var run = Run()
        run.look(0, Self.found(Self.read("example-tool")))
        run.look(5, Self.found(Self.read("example-tool", identifier: nil)))
        run.look(10, Self.found(Self.read(nil)))
        #expect(Self.record(run)?.executablePath == .unknown(.notReported))
    }

    @Test func `the path kept is the one of the program that runs, not of the one before it`() {
        var run = Run()
        run.look(0, Self.found(Self.read("example-tool")))
        // Another program of the same short name.
        run.look(5, Self.found(Self.read("other/example-tool", identifier: Self.otherBuild)))
        run.look(10, Self.found(Self.read(nil, identifier: Self.otherBuild)))
        #expect(Self.record(run)?.executablePath == Fixture.path("other/example-tool"))
        #expect(Self.record(run)?.signing == .unknown(.notReported))
        // The first program again, its own file gone by now: the path held is not its.
        run.look(15, Self.found(Self.read(nil)))
        #expect(Self.record(run)?.executablePath == .unknown(.notReported))
    }

    @Test func `a process never read with a path has none, and a pid's next process gets none from the last`() {
        var run = Run()
        run.look(0, Self.found(Self.read("example-tool")))
        let next = Fixture.key(Self.tool.pid, started: 40)
        let outcome = run.look(5, Self.found(Self.read(nil, key: next)))
        #expect(outcome.processEvents.map(\.summary) == ["exited 101", "appeared 101"])
        #expect(Self.record(run, next)?.executablePath == .unknown(.notReported))
        #expect(run.state.programIdentifiers.isEmpty)
    }

    @Test func `a process that waits over the limit is reported with the path it was first read with`() {
        var run = Run(limit: 1)
        let early = Fixture.facts(Fixture.key(50))
        run.look(0, Self.found(early, Self.read("example-tool")))
        run.look(5, Self.found(early, Self.read(nil)))
        run.look(10, Self.found(Self.read(nil)))
        #expect(run.look(15, Self.found(Self.read(nil))).processEvents.map(\.summary) == ["appeared 101"])
        #expect(Self.record(run)?.executablePath == Fixture.path("example-tool"))
        #expect(run.violations.isEmpty)
    }

    @Test func `a round of the fork watch keeps a path as a look does, and drops it as one does`() {
        var run = Run()
        run.look(0, Self.found(Fixture.facts(Fixture.key(50))))
        let round = { (facts: ProcessFacts) in
            RoundFindings(rereads: [Self.tool: ProcessReading(pid: Self.tool.pid, facts: .success(facts))])
        }
        let child = ProcessReading(pid: Self.tool.pid, facts: .success(Self.read("example-tool")))
        run.round(1, RoundFindings(children: [child]))
        #expect(run.round(2, round(Self.read(nil))).processEvents.isEmpty)
        #expect(Self.record(run)?.executablePath == Fixture.path("example-tool"))
        let execed = run.round(3, round(Self.read(nil, identifier: Self.otherBuild)))
        #expect(execed.processEvents.map(\.summary) == ["changed 101"])
        #expect(Self.record(run)?.executablePath == .unknown(.notReported))
        #expect(run.violations.isEmpty)
    }

    @Test func `a forked parent whose file is gone reads as unchanged, and as changed once it runs another program`() {
        var run = Run()
        run.look(0, Self.found(Self.read("example-tool")))
        let recorded = Self.record(run).map(run.state.facts(saying:))
        #expect(recorded.map { Self.read(nil).saysTheSame(as: $0) } == true)
        #expect(recorded.map { Self.read(nil, identifier: Self.otherBuild).saysTheSame(as: $0) } == false)
    }

    /// The path is known and no signature was read for it: its check is asked for and fails, which is an answer.
    @Test func `one whose file goes before it was asked who signed it does not hold the first pass up`() {
        var mac = AskedMac(running: 40)
        mac.processes[35].programIdentifier = .known(Self.build)
        mac.look()
        mac.processes[35].executablePath = .unknown(.notReported)
        mac.answers[AskedMac.key(35)] = .failed(.notSupported)
        #expect(mac.lookThatEndsIt() == 3)
        #expect(mac.signed == 39)
    }
}
