// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import Testing

/// Programs that were read and are nobody's: one that nobody signed, and one of whose signature the check gave no
/// answer (store.md §15.9). In a browser's folder the first keeps where it connects, and the second counts as one that
/// nobody could read.
struct NobodysProgramTests {
    typealias Place = BrowserPlaceRuleTests.Place

    /// Whoever signed it, and wherever it is. A check can give no answer for a reason of the system's own, and who a
    /// program belongs to must not rest on that.
    @Test(arguments: [nil, "EXAMPLEWEB", "EXAMPLETEAM"], Place.allCases)
    func `a signature that was not checked is judged as one that is not valid`(team: String?, place: Place) throws {
        let listed = BrowserSignature(teamIdentifier: team, signingIdentifier: "com.example.any", programName: "any")
        let app = ObservedString("/Applications/Example Browser.app")
        for (isPlatform, isAdHoc) in [(false, false), (true, false), (false, true), (true, true)] {
            let signings = [SignatureValidity.invalid, .notChecked].map { validity in
                MadeProcess.signature(
                    "com.example.any", team: team, validity: validity, isPlatformBinary: isPlatform, isAdHoc: isAdHoc
                )
            }
            #expect(BrowserRule.isSameSigner(signings[0], signings[1]), "so a row of the one covers the other")
            let attributions = try signings.map { try BrowserPlaceRuleTests.attribution(place, .known($0)) }
            for signer in [BrowserSigner.team("EXAMPLEWEB"), .macOS, .notKnown] {
                for signatures in [[], [listed]] {
                    let list = BrowserList(bundlePaths: [app], signer: signer, signatures: signatures)
                    let says = attributions.map { attribution in
                        [
                            BrowserRule.decision(for: BrowserEvidence(attribution), in: list).isKept,
                            list.refusesFarEnd(of: attribution), list.clearsFarEnd(of: attribution),
                            list.isKnownBrowser(attribution),
                        ]
                    }
                    #expect(says[0] == says[1], "\(signer), platform \(isPlatform), ad hoc \(isAdHoc)")
                }
            }
        }
    }

    /// A bad certificate part, and what can be read of a browser too whose file is written over while it runs.
    private static let unconfirmed = [
        MadeProcess.signature("com.example.hidden", team: nil, validity: .notChecked),
        MadeProcess.signature("com.example.browser", team: nil, validity: .invalid),
        MadeProcess.signature("com.example.browser", team: "EXAMPLEWE", validity: .invalid),
        MadeProcess.signature("com.example.hidden", team: "EXAMPLETEAM", validity: .invalid),
    ]

    /// A bench with one connection of a program, reported at second 100 of the clock.
    private static func bench(_ process: MadeProcess) -> (bench: CoreBench, flow: MadeFlow) {
        var bench = CoreBench(browsers: MadeProcess.signedBrowsers)
        bench.add(process)
        bench.pass(0)
        bench.subscribe()
        bench.subscribeToSessions()
        bench.pass(100)
        let flow = MadeFlow(1, process, at: 100)
        bench.look(.appeared(flow.record()))
        return (bench, flow)
    }

    /// From the look that finds it to what is stored: as of one that nobody could read, though its record has what was
    /// read.
    @Test(arguments: unconfirmed)
    func `a planted program with no confirmed signature is held, and stored without where it went`(
        signing: SigningIdentity
    ) {
        var planted = MadeProcess.planted(10)
        planted.signing = signing
        var (bench, flow) = Self.bench(planted)
        bench.pass(14.9)
        #expect(bench.core.waiting.count == 1)
        #expect(bench.core.queue.items.isEmpty)
        bench.pass(1.1)
        #expect(bench.core.waiting.isEmpty)
        bench.commit()
        #expect(bench.isFarEndKept(flow) == false)
        #expect(!bench.wasFarEndStored(flow))
        #expect(bench.row(flow)?.attribution.actor.key == ActorKey(of: planted.actor), "under the browser's name")
        #expect(bench.row(flow)?.attribution.process?.signing == .known(signing))
        #expect(bench.core.counts.farEndsNotKept.timeLimit == 1)
        #expect(bench.core.tail.farEnd(of: flow.id)?.remote == FlowFact(flow.remote), "shown while it is recent")
        #expect(bench.sink.refusals.isEmpty)
    }

    /// From the look that finds it to what is stored. Nothing of it is waited for.
    private static func expectStoredAtOnce(_ process: MadeProcess, sourceLocation: SourceLocation = #_sourceLocation) {
        var (bench, flow) = Self.bench(process)
        bench.pass(0.4)
        #expect(bench.core.waiting.isEmpty, sourceLocation: sourceLocation)
        bench.commit()
        #expect(bench.isFarEndKept(flow) == true, sourceLocation: sourceLocation)
        let itself = ActorKey(of: .program(path: ObservedString(process.path)))
        #expect(bench.row(flow)?.attribution.actor.key == itself, sourceLocation: sourceLocation)
        #expect(
            bench.core.counts.farEndsKept.byPath == 1, "on the weaker evidence: nothing was verified",
            sourceLocation: sourceLocation
        )
        #expect(bench.sink.refusals.isEmpty, sourceLocation: sourceLocation)
    }

    /// By the kernel's own word. No file that is being written makes the kernel say so of a browser that runs.
    @Test func `a planted program that is nobody's is stored under its own name at once`() {
        var planted = MadeProcess.planted(10)
        planted.signing = .ofNobody
        Self.expectStoredAtOnce(planted)
    }

    /// Its signature says as little there as in the browser's folder, but that it is the browser's nothing says.
    @Test(arguments: unconfirmed + [.ofNobody])
    func `the same program elsewhere is stored under its own name at once`(signing: SigningIdentity) {
        var started = MadeProcess.started(10)
        started.signing = signing
        Self.expectStoredAtOnce(started)
    }
}
