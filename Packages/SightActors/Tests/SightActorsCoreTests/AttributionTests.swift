// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore
import Testing

struct AttributionTests {
    static let root = SessionRoot(
        process: Tree.key(700, at: 20),
        agent: FixtureRecognizer.exampleAgent,
        rule: .codeSignature
    )

    static let samples: [Attribution] = [
        Attribution(
            process: Tree.key(701, at: 21),
            actor: .session(root),
            enclosing: SessionChain.none,
            link: .ancestor(depth: 1),
            walkEnd: .launchd,
            responsibility: .notReported(.notCovered)
        ),
        Attribution(
            process: Tree.key(701, at: 21),
            actor: .session(root),
            enclosing: SessionChain.none,
            link: .remembered,
            walkEnd: .notInTable,
            responsibility: .notReported(.notReported)
        ),
        Attribution(
            process: Tree.key(471, at: 9),
            actor: .session(root),
            enclosing: SessionChain.none,
            link: .responsibleProcess(Tree.key(700, at: 20)),
            walkEnd: .launchd,
            responsibility: .another(Tree.key(700, at: 20))
        ),
        Attribution(
            process: Tree.key(452, at: 10),
            actor: .app(bundlePath: ObservedString("/Applications/Example Editor.app")),
            enclosing: nil,
            link: .ancestor(depth: 1),
            walkEnd: .launchd,
            responsibility: .notReported(.notCovered)
        ),
        Attribution(
            process: Tree.key(300, at: 1),
            actor: .system,
            enclosing: nil,
            link: .itself,
            walkEnd: .launchd,
            responsibility: .itself
        ),
        Attribution(
            process: Tree.key(310, at: 40),
            actor: .program(path: ObservedString("/usr/bin/curl")),
            enclosing: nil,
            link: .itself,
            walkEnd: .parentUnknown(.notReported),
            responsibility: .notReported(.notCovered)
        ),
        Attribution(
            process: Tree.key(320, at: 41),
            actor: .notKnown(.notReported),
            enclosing: nil,
            link: .itself,
            walkEnd: .depthLimit,
            responsibility: .notReported(.notCovered)
        ),
    ]

    @Test(arguments: samples)
    func `an attribution survives coding unchanged`(attribution: Attribution) throws {
        #expect(try Coding.throughJSON(attribution) == attribution)
        #expect(try Coding.throughPropertyList(attribution) == attribution)
    }

    @Test(arguments: [
        (WalkEnd.launchd, AttributionStrength.observed),
        (.remembered, .incomplete),
        (.notInTable, .incomplete),
        (.parentGone, .incomplete),
        (.parentNotOlder, .incomplete),
        (.parentUnknown(.notCovered), .incomplete),
        (.depthLimit, .incomplete),
        (.depthLimitAnchored, .incomplete),
    ])
    func `a fallback is only as strong as the walk that led to it`(end: WalkEnd, strength: AttributionStrength) {
        let attribution = Attribution(
            process: Tree.key(310, at: 40),
            actor: .program(path: ObservedString("/usr/bin/curl")),
            enclosing: nil,
            link: .itself,
            walkEnd: end,
            responsibility: .notReported(.notCovered)
        )
        #expect(attribution.strength == strength)
    }

    @Test(arguments: [
        (Responsibility.itself, AttributionStrength.observed, Incompleteness?.none),
        (.notReported(.notCovered), .incomplete, .mayHaveBeenDetached(.notReported(.notCovered))),
        (.notReported(.notReported), .incomplete, .mayHaveBeenDetached(.notReported(.notReported))),
        (.another(Tree.key(1, at: 0)), .incomplete, .mayHaveBeenDetached(.another(Tree.key(1, at: 0)))),
    ])
    func `macOS is observed only for a process reported responsible for itself`(
        responsibility: Responsibility,
        strength: AttributionStrength,
        reason: Incompleteness?
    ) {
        let attribution = Attribution(
            process: Tree.key(300, at: 1),
            actor: .system,
            enclosing: nil,
            link: .itself,
            walkEnd: .launchd,
            responsibility: responsibility
        )

        #expect(attribution.strength == strength)
        #expect(attribution.whyIncomplete == reason)
    }

    @Test func `macOS from a walk that stopped before launchd says so`() {
        let attribution = Attribution(
            process: Tree.key(300, at: 1),
            actor: .system,
            enclosing: nil,
            link: .itself,
            walkEnd: .parentGone,
            responsibility: .itself
        )

        #expect(attribution.whyIncomplete == .walkStopped(.parentGone))
    }

    @Test(arguments: [
        (WalkEnd.depthLimit, AttributionLink.itself, AttributionStrength.incomplete),
        (.depthLimit, .ancestor(depth: 3), .incomplete),
        (.depthLimit, .remembered, .remembered),
        (.depthLimitAnchored, .itself, .observed),
        (.depthLimitAnchored, .remembered, .remembered),
    ])
    func `a session from a cut walk is incomplete unless it is anchored or rests on memory`(
        end: WalkEnd,
        link: AttributionLink,
        strength: AttributionStrength
    ) {
        let attribution = Attribution(
            process: Tree.key(701, at: 21),
            actor: .session(Self.root),
            enclosing: SessionChain.notKnown,
            link: link,
            walkEnd: end,
            responsibility: .notReported(.notCovered)
        )

        #expect(attribution.strength == strength)
        // Only an incomplete answer gives a reason, so a remembered one never says it is incomplete.
        #expect(attribution.whyIncomplete == (strength == .incomplete ? .walkStopped(end) : nil))
    }

    @Test func `an app or program reached by a whole chain is observed whatever its responsibility`() {
        let program = Attribution(
            process: Tree.key(310, at: 40),
            actor: .program(path: ObservedString("/usr/bin/curl")),
            enclosing: nil,
            link: .itself,
            walkEnd: .launchd,
            responsibility: .notReported(.notCovered)
        )
        let cut = Attribution(
            process: Tree.key(310, at: 40),
            actor: .program(path: ObservedString("/usr/bin/curl")),
            enclosing: nil,
            link: .itself,
            walkEnd: .parentGone,
            responsibility: .itself
        )

        #expect(program.strength == .observed)
        #expect(program.whyIncomplete == nil)
        #expect(cut.whyIncomplete == .walkStopped(.parentGone))
    }

    @Test func `a session is as strong as its weakest link, whatever lies above its root`() {
        let read = Attribution(
            process: Tree.key(701, at: 21),
            actor: .session(Self.root),
            enclosing: SessionChain.none,
            link: .ancestor(depth: 1),
            walkEnd: .parentGone,
            responsibility: .notReported(.notCovered)
        )
        let kept = Attribution(
            process: Tree.key(701, at: 21),
            actor: .session(Self.root),
            enclosing: SessionChain.none,
            link: .remembered,
            walkEnd: .launchd,
            responsibility: .notReported(.notCovered)
        )

        #expect(read.strength == .observed)
        #expect(kept.strength == .remembered)
    }

    @Test func `not knowing is the weakest answer`() {
        let unknown = Attribution(
            process: Tree.key(320, at: 41),
            actor: .notKnown(.notReported),
            enclosing: nil,
            link: .itself,
            walkEnd: .launchd,
            responsibility: .notReported(.notCovered)
        )
        #expect(unknown.strength == .none)
        #expect(AttributionStrength.allCases == [.none, .incomplete, .remembered, .observed])
        #expect(AttributionStrength.none < .incomplete)
        #expect(AttributionStrength.remembered < .observed)
    }

    @Test func `an attribution names its session root when it has one`() {
        #expect(Self.samples[0].session == Self.root)
        #expect(Self.samples[4].session == nil)
    }

    @Test func `printing an attribution never shows a path`() {
        for attribution in Self.samples {
            var dumped = ""
            dump(attribution, to: &dumped)
            let printed = "\(attribution) \(String(reflecting: attribution)) \(dumped)"
            #expect(!printed.contains("/Applications"))
            #expect(!printed.contains("/usr/bin"))
            #expect(!printed.contains("curl"))
        }
    }
}

struct ProcessSnapshotTests {
    @Test func `a snapshot finds a process by its pid and start time, never by its pid alone`() {
        var tree = Tree()
        let key = tree.add(800, at: 30, parent: Tree.launchd, .curl)
        let snapshot = tree.snapshot

        #expect(snapshot.process(key)?.key == key)
        #expect(snapshot.process(Tree.key(800, at: 31)) == nil)
        #expect(snapshot.count == 1)
    }

    @Test func `the later of two records for one process wins`() {
        var tree = Tree()
        let key = tree.add(800, at: 30, parent: Tree.launchd, .posixShell)
        tree.add(800, at: 30, parent: Tree.launchd, .curl)

        let snapshot = tree.snapshot

        #expect(snapshot.count == 1)
        #expect(snapshot.process(key)?.executablePath == Program.curl.path)
    }

    @Test func `a snapshot survives coding unchanged, in key order`() throws {
        let tree = SameInputSameAnswerTests.everything()
        let snapshot = tree.snapshot

        let decoded = try Coding.throughJSON(snapshot)

        #expect(decoded == snapshot)
        #expect(try Coding.throughPropertyList(snapshot) == snapshot)
        let order = snapshot.processes.map(\.key)
        #expect(order == order.sorted { ($0.pid, $0.startMicroseconds) < ($1.pid, $1.startMicroseconds) })
    }
}

struct AgentKeyTests {
    @Test func `an agent key codes as its bare text, also as a dictionary key`() throws {
        let key = AgentKey(rawValue: "example-agent")
        #expect(try JSONEncoder().encode(key) == Data(#""example-agent""#.utf8))
        let byAgent = [key: 1]
        #expect(try JSONEncoder().encode(byAgent) == Data(#"{"example-agent":1}"#.utf8))
        #expect(try Coding.throughJSON(byAgent) == byAgent)
    }
}
