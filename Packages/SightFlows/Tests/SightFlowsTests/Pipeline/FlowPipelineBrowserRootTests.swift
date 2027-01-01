// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
@testable import SightActorsSessions
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// One signed program from the opening look through the write. The registry recognizes it as an agent.
@Suite(.timeLimit(.minutes(10)))
struct FlowPipelineBrowserRootTests {
    enum Listing: CaseIterable {
        case own, defaultBrowser, added
        /// The default browser's main program has another identifier under the same team, or no known signature.
        case anotherProgram, signatureMissing
        /// Registration to open web links puts the app on none of the three lists.
        case opensLinks

        var keepsFarEnd: Bool {
            switch self {
            case .own, .defaultBrowser, .added: false
            case .anotherProgram, .signatureMissing, .opensLinks: true
            }
        }
    }

    private static func lists(_ listing: Listing, for program: SeamProgram) throws -> (BrowserList, ToldRecognizer) {
        let registry = MadeRegistry([.agent(.signature(team: "EXAMPLEWEB", identifier: "com.example.browser"))])
        let own = listed("EXAMPLEWEB", "com.example.browser", "Example Browser")
        let other = listed("EXAMPLEWEB", "com.example.web-helper", "web-helper")
        let pair = try AgentsAndBrowsers(
            bundledAgents: registry, bundledBrowsers: listing == .own ? [other, own] : [other]
        )
        let place = "/Applications/Example Browser.app"
        let main = listing == .anotherProgram ? place + "/Contents/MacOS/Other" : program.path
        let signing = listing == .anotherProgram
            ? MadeProcess.signature("com.example.other", team: "EXAMPLEWEB") : program.signing
        let app = try #require(BrowserApp(
            place: ObservedString(place), name: ObservedString("Example Browser"), program: ObservedString(main),
            signing: listing == .signatureMissing ? nil : signing
        ))
        #expect((app.signature == nil) == (listing == .signatureMissing))
        let isDefault = [Listing.defaultBrowser, .anotherProgram, .signatureMissing].contains(listing)
        let list = BrowserList(
            own: listing == .own ? [BrowserPlace(app, signer: .team("EXAMPLEWEB"))] : [],
            defaultBrowser: isDefault ? [app] : [], added: listing == .added ? [app] : [], signaturesOf: pair
        )
        return (list, ToldRecognizer(pair.checkedMatcher, answers: [:]))
    }

    @Test(arguments: Listing.allCases)
    func `a registry session goes by its own signature before anything reaches the store`(
        listing: Listing
    ) async throws {
        let lines = ServiceLines(inside: 0, outside: 0, of: .browser)
        let (list, recognizer) = try Self.lists(listing, for: lines.program)
        let (service, _) = try await lines.service(recognizer: recognizer)
        let rig = PipelineRig(over: service)
        await rig.pipeline.change(to: list, agents: .none) {}
        await rig.pipeline.start()
        try await rig.eventually("The provider is read") { await rig.isLive() }
        var flow = MadeFlow(1, nil)
        flow.process = lines.agent
        rig.provider.send(.appeared(flow.record()), .lookedAt(CoreBench.streamTime(0)))
        try await rig.pass(16, until: "The connection is stored") { await rig.rows()[flow.id] != nil }
        await rig.stop()
        await service.stop()

        let model = await rig.sink.model
        #expect(model.browsers == list)
        #expect(model.refusals.isEmpty)
        #expect(model.farEndsLeftOut == 0)
        let changes = model.batches.flatMap(\.changes)
        try #require(changes.count == 1)
        guard case let .opened(opening) = changes[0] else {
            Issue.record("No opening")
            return
        }
        let root = try #require(opening.attribution.rootProgram)
        let session = SessionRoot(process: lines.agent, agent: AgentKey(rawValue: "example-0"), rule: .codeSignature)
        #expect(root.session == session)
        #expect(opening.attribution.joinFlags.isEmpty)
        #expect(root.path.value == ObservedString(lines.program.path))
        #expect(root.signing.value == lines.program.signing)
        if listing.keepsFarEnd {
            #expect(opening.facts.remote == FlowFact(flow.remote))
        } else {
            #expect(opening.facts == opening.facts.farEndNotKept())
        }
    }
}
