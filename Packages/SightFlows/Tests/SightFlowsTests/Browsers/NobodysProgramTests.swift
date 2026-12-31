// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import Testing

/// Programs that were read and are nobody's: one that nobody signed, and one of whose signature the check gave no
/// answer (store.md §15.9). In a browser's folder either counts as one that nobody could read.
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

    /// What is read of a browser too, whose file is written out of order while it runs.
    private static let unconfirmed = [
        SigningIdentity.ofNobody, MadeProcess.signature("com.example.hidden", team: nil, validity: .notChecked),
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

    /// Its signature says as little there as in the browser's folder, but that it is the browser's nothing says.
    @Test(arguments: unconfirmed)
    func `the same program elsewhere is stored under its own name at once`(signing: SigningIdentity) {
        var started = MadeProcess.started(10)
        started.signing = signing
        var (bench, flow) = Self.bench(started)
        bench.pass(0.4)
        #expect(bench.core.waiting.isEmpty)
        bench.commit()
        #expect(bench.isFarEndKept(flow) == true)
        #expect(bench.row(flow)?.attribution.actor.key
            == ActorKey(of: .program(path: ObservedString(started.path))))
        #expect(bench.core.counts.farEndsKept.byPath == 1, "on the weaker evidence: nothing was verified")
        #expect(bench.sink.refusals.isEmpty)
    }
}
