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
            link: .ancestor(depth: 1),
            walkEnd: .launchd
        ),
        Attribution(process: Tree.key(701, at: 21), actor: .session(root), link: .remembered, walkEnd: .notInTable),
        Attribution(
            process: Tree.key(471, at: 9),
            actor: .session(root),
            link: .responsibleProcess(Tree.key(700, at: 20)),
            walkEnd: .launchd
        ),
        Attribution(
            process: Tree.key(452, at: 10),
            actor: .app(bundlePath: ObservedString("/Applications/Example Editor.app")),
            link: .ancestor(depth: 1),
            walkEnd: .launchd
        ),
        Attribution(process: Tree.key(300, at: 1), actor: .system, link: .itself, walkEnd: .launchd),
        Attribution(
            process: Tree.key(310, at: 40),
            actor: .program(path: ObservedString("/usr/bin/curl")),
            link: .itself,
            walkEnd: .parentUnknown(.notReported)
        ),
        Attribution(
            process: Tree.key(320, at: 41),
            actor: .notKnown(.notReported),
            link: .itself,
            walkEnd: .depthLimit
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
    ])
    func `a fallback is only as strong as the walk that led to it`(end: WalkEnd, strength: AttributionStrength) {
        let attribution = Attribution(
            process: Tree.key(310, at: 40),
            actor: .program(path: ObservedString("/usr/bin/curl")),
            link: .itself,
            walkEnd: end
        )
        #expect(attribution.strength == strength)
    }

    @Test func `a session is as strong as its weakest link, whatever lies above its root`() {
        let read = Attribution(
            process: Tree.key(701, at: 21),
            actor: .session(Self.root),
            link: .ancestor(depth: 1),
            walkEnd: .parentGone
        )
        let kept = Attribution(
            process: Tree.key(701, at: 21),
            actor: .session(Self.root),
            link: .remembered,
            walkEnd: .launchd
        )

        #expect(read.strength == .observed)
        #expect(kept.strength == .remembered)
    }

    @Test func `not knowing is the weakest answer`() {
        let unknown = Attribution(
            process: Tree.key(320, at: 41),
            actor: .notKnown(.notReported),
            link: .itself,
            walkEnd: .launchd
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
