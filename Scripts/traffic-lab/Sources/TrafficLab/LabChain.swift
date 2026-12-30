// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
import SightFlows
import SightNet
import SightSampling
import SightSamplingLive

/// Sight's own chain from a look to a stored connection, put together as the app does: the sampler with its live
/// readers and fork watch, the sessions, and the pipeline that joins the two. The lab stands in at three places alone:
/// the list of processes (`LabProcesses`), what a stand-in's signature says (`LabSigningReader`), and the store
/// (`LabSink`).
struct LabChain: Sendable {
    let clock: LabClock
    let processes: LabProcesses
    let reads: LabReads
    let provider: SamplingProvider
    let sessions: SessionService<AgentMatcher>
    let sink: LabSink
    let pipeline: FlowPipeline

    /// Starts all of it. With `isWatched` the sampler looks every second, as while a page of connections is open, and
    /// every five seconds without.
    static func start(
        clock: LabClock,
        folder: LabFolder,
        owners: [UInt16: LabOwner],
        isWatched: Bool
    ) async throws -> LabChain {
        // The lab's sessions have no project to be told apart by, so the home folder is made up and none is read.
        guard let home = ProjectRule(home: "/Users/example") else { throw LabFailure.notMade("the rule of projects") }
        let matcher = try LabAgents.matcher()
        let browsers = try browsers(folder)
        let person = LiveProcessReader.currentUserID
        let processes = LabProcesses()
        let reads = LabReads(clock: clock)
        let provider = SamplingProvider(
            configuration: SamplingConfiguration(personUserID: person, connectionIDBase: UUID()),
            processes: processes,
            sockets: LiveSocketReader(),
            signing: SigningQueue(reader: LabSigningReader(folder)),
            queue: reads,
            clock: clock,
            forkWatch: LiveForkWatch(personUserID: person),
            roundQueue: SerialReadQueue(qualityOfService: .default, label: "rounds")
        )
        await provider.setConnectionAttention(Attention(isWatched: isWatched, focus: []))
        await provider.switchOn()
        let sessions = await SessionService.start(
            provider: provider, recognizer: matcher, began: Date(), home: home
        )
        let sink = LabSink(owners: owners, clock: clock)
        let pipeline = FlowPipeline(
            sources: [source(provider, clock)],
            sessions: FlowSessionFeed(
                id: .sampling, sessions: sessions, processes: sessions, streamTime: { clock.date }
            ),
            sink: sink,
            clock: FlowClock(
                appStarted: clock.date,
                elapsed: { clock.now },
                storeTime: { clock.date },
                sleep: { try await clock.sleep(until: $0) }
            ),
            personUserID: person,
            browsers: browsers,
            agents: agents(matcher)
        )
        await pipeline.start()
        return LabChain(
            clock: clock, processes: processes, reads: reads, provider: provider, sessions: sessions, sink: sink,
            pipeline: pipeline
        )
    }

    /// Stops it, the last part first, as the app does. The pipeline hands over what it holds.
    func stop() async {
        await pipeline.stop(rebuilding: false)
        await sessions.stop()
        await provider.switchOff()
    }

    private static func source(_ provider: SamplingProvider, _ clock: LabClock) -> FlowSource {
        FlowSource(id: .sampling, provider: provider, streamTime: { clock.date }, status: {
            let status = await provider.status
            let state: CoverageState = switch status.reading {
            case .off: .switchedOff
            case .stuck, .behind, .notObserving: .overdue
            case .starting, .quiet, .behindCap: .looking
            }
            let capabilities: ProcessCapabilities = await provider.capabilities()
            return FlowSourceStatus(
                state: state,
                processesOverLimit: FlowFact(capabilities.processesOverLimit),
                watchLimited: status.watchLimited,
                lookLimited: status.lookLimited
            )
        })
    }

    /// The lab's browser alone, as the person's default one: none of Sight's own list is among the lab's programs.
    ///
    /// It is handed over as the app does one whose signature could not be read (`BrowserListMaker`), so it is known by
    /// its place and by nothing else. Its signature is ad hoc, by which no program is known.
    private static func browsers(_ folder: LabFolder) throws -> BrowserList {
        let noLists = AgentsAndBrowsers(
            bundledBytes: [], compiledDigest: CompiledDigests.agents, accepted: AcceptedDataFiles(), bundledBrowsers: []
        )
        let browser = BrowserApp(
            place: ObservedString(folder.browserBundle),
            name: ObservedString(StandInName.browser.rawValue),
            program: ObservedString(folder.path(of: .browser)),
            signing: nil
        )
        guard let browser else { throw LabFailure.notMade("the lab's browser") }
        return BrowserList(own: [], defaultBrowser: [browser], added: [], signaturesOf: noLists)
    }

    private static func agents(_ matcher: AgentMatcher) -> FlowAgents {
        FlowAgents(matcher.registry.entries.map { entry in
            (key: entry.key, agent: FlowAgent(kind: .agent, name: entry.name))
        })
    }
}
