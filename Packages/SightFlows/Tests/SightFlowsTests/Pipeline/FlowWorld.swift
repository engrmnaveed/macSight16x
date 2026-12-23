// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
@testable import SightFlows
import SightNet
import Testing

/// A made-up process, with what the pipeline can find out about it and when.
struct WorldProcess {
    enum Kind: CaseIterable {
        case app, tool, program, browser, helper
        /// A program that is no browser's, whose file is called what a listed one's is.
        case lookalike
        /// A copy of a listed browser's program under another name, which only its signature shows.
        case renamed
    }

    let kind: Kind
    var made: MadeProcess

    init(_ kind: Kind, _ pid: Int32) {
        self.kind = kind
        made = switch kind {
        case .app: .app(pid)
        case .tool: .tool(pid)
        case .program: MadeProcess(pid: pid)
        case .browser: .browser(pid)
        case .helper: .helper(pid)
        case .lookalike: MadeProcess(pid: pid, path: "/opt/example/bin/web-helper")
        case .renamed: .renamed(pid)
        }
    }

    /// Whether where it connects may never be stored, by the list every world starts with. A renamed copy's may, until
    /// its signature is known.
    var isBrowser: Bool {
        kind == .browser || kind == .helper
    }

    /// Whether its signature becomes known: it comes, and before the process is gone.
    var isSignatureRead: Bool {
        made.knownAt != nil && made.signedAt.map { $0 <= made.exitAt ?? .infinity } == true
    }

    /// When it can first be known whether it is a browser; `nil` when it never can.
    var settles: Double? {
        guard let known = made.knownAt else { return nil }
        guard kind == .helper || kind == .lookalike else { return known }
        return isSignatureRead ? made.signedAt.map { max(known, $0) } : nil
    }

    /// When nothing more can be learned of it; `nil` when that never comes.
    var isFinal: Double? {
        guard let known = made.knownAt else { return nil }
        return [made.signedAt, made.exitAt].compactMap(\.self).min().map { max(known, $0) }
    }
}

/// A made-up while: processes that become known late or never, connections that come and go, readers that fall behind,
/// streams that end, a store that is slow or fails, and what the person and the app may do meanwhile. Everything in it
/// comes from one seed.
struct FlowWorld {
    /// What may happen in it.
    enum Event: CaseIterable {
        case slowStore, failingStore, endedStream, newBrowsers, crash, erase
    }

    static let length = 150.0

    /// The other list: the example app is a browser too.
    static let longerList = BrowserList(
        bundlePaths: ["/Applications/Example Browser.app", "/Applications/Example.app"].map { ObservedString($0) },
        signatures: MadeProcess.browsers.signatures
    )

    let seed: UInt64
    let allowed: Set<Event>
    var random: SeededGenerator
    var bench: CoreBench
    let processes: [ProcessKey: WorldProcess]
    private(set) var flows: [ConnectionProviderID: [WorldFlow]]
    var providers: [ConnectionProviderID: WorldProvider] = [:]
    var ledgers: [ConnectionProviderID: WorldLedger] = [:]
    private(set) var sessions: WorldSessions
    /// What the session feed sent and was not read yet.
    private var sessionEvents: [SessionEvent] = []
    private var isFeedOpen = false
    private var subscribeAt: [ConnectionProviderID: Double] = [:]
    private var lookAt: [ConnectionProviderID: Double] = [:]
    private let bufferLimit: Int

    // What it notes on the way, for the checks.

    /// The rows the store had when Sight crashed.
    var past: Set<ConnectionID> = []
    /// Far ends lost for want of room before a crash started the counts anew.
    private(set) var lostToRoom = 0
    var checkedBatches = 0
    /// When the store was first seen to know each run, in store time.
    var opened: [FlowRunID: Date] = [:]
    var hasNewBrowsers = false
    /// How often each thing happened, so that a set of worlds can show it had them all.
    private(set) var happened: [Event: Int] = [:]
    var violations = 0

    init(seed: UInt64) {
        self.seed = seed
        var random = SeededGenerator(seed: seed)
        // One world in four has nothing but late facts and readers that fall behind.
        allowed = switch seed % 4 {
        case 0: []
        case 1: [.slowStore, .failingStore, .endedStream]
        default: Set(Event.allCases)
        }
        let isSmall = seed % 4 >= 2 && random.oneIn(2)
        let limits = isSmall
            ? FlowLimits(
                held: Int.random(in: 3 ... 12, using: &random), queue: 40, batch: 7, recentFarEnds: 5, ended: 3
            )
            : FlowLimits()
        let sources: [ProviderCapabilities] = switch Int.random(in: 0 ..< 4, using: &random) {
        case 0: [.contentFilter(watchOnly: true)]
        case 1: [.sampling, .contentFilter(watchOnly: true)]
        default: [.sampling]
        }
        bench = CoreBench(sources, limits: limits)
        let made = Self.processes(&random)
        processes = Dictionary(uniqueKeysWithValues: made.map { ($0.made.key, $0) })
        for process in made {
            bench.add(process.made)
        }
        flows = [:]
        for (place, source) in sources.enumerated() {
            flows[source.provider] = Self.flows(of: made, source.provider, from: place * 1000, &random)
        }
        sessions = WorldSessions(&random)
        bufferLimit = random.oneIn(2) ? 500 : Int.random(in: 6 ... 30, using: &random)
        self.random = random
        start()
    }

    /// Sight starts: every provider begins to look, and is subscribed to.
    private mutating func start() {
        for (source, flows) in flows {
            let now = bench.now
            // A provider that just began knows nothing of what was over, and has new names for what is open.
            let left = flows.filter { $0.closes > now }.map { flow in
                WorldFlow(
                    flow: flow.flow, opens: max(flow.opens, now), closes: flow.closes, blinks: flow.blinks,
                    farEndKnown: flow.farEndKnown
                )
            }
            providers[source] = bench.capabilities[source].map { WorldProvider($0, left, bufferLimit: bufferLimit) }
            ledgers[source] = WorldLedger()
            lookAt[source] = now
            subscribeAt[source] = now + random.seconds(0 ... 2)
        }
    }

    // MARK: - Running it

    /// Plays it to its end.
    mutating func run() {
        while bench.now < Self.length {
            advance(by: random.seconds(0.25 ... 3))
            if let event = Event.allCases.randomElement(using: &random), allowed.contains(event), random.oneIn(20) {
                happen(event)
            }
            deliver(random.oneIn(3) ? Int.random(in: 0 ... 10, using: &random) : .max)
            checkSteps()
        }
    }

    /// Lets it come to rest: the store answers, every event is read, and everything held is written.
    mutating func settle() {
        bench.sink.failures = []
        bench.answerStore()
        for _ in 0 ..< 200 {
            advance(by: 1)
            deliver(.max)
            checkSteps()
            let isRead = providers.values.allSatisfy { $0.isSubscribed && $0.isIdle }
                && isFeedOpen && sessionEvents.isEmpty
            if isRead, bench.core.effects.isEmpty, bench.core.waiting.isEmpty, bench.now > Self.length + 60 {
                break
            }
        }
        bench.commit()
        checkSteps()
    }

    /// Moves the clock on, with the looks and the subscriptions that fall in between.
    private mutating func advance(by seconds: Double) {
        let end = bench.now + seconds
        while let next = (Array(lookAt.values) + Array(subscribeAt.values)).min(), next <= end {
            bench.pass(max(0, next - bench.now))
            for source in providers.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
                if let due = lookAt[source], due <= bench.now {
                    providers[source]?.look(at: bench.now, &random)
                    lookAt[source] = bench.now + (providers[source]?.step ?? 1)
                }
                if let due = subscribeAt[source], due <= bench.now {
                    subscribe(to: source)
                }
            }
        }
        bench.pass(end - bench.now)
    }

    private mutating func subscribe(to source: ConnectionProviderID) {
        subscribeAt[source] = nil
        if providers[source]?.hasLooks == false {
            // With exact times nothing is behind: it knows all that happened until now.
            providers[source]?.look(at: bench.now, &random)
        }
        providers[source]?.subscribe()
        ledgers[source]?.begin()
        bench.begin(source)
    }

    /// Reads some events of each provider, as far as there is room for them.
    private mutating func deliver(_ most: Int) {
        for source in providers.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            var count = 0
            while count < most, bench.core.canRead(source), let event = providers[source]?.next(&random) {
                ledgers[source]?.take(event, at: bench.now)
                bench.send(event, from: source)
                count += 1
            }
        }
        deliverSessions()
        bench.tick()
    }

    private mutating func deliverSessions() {
        if !isFeedOpen, bench.core.canReadSessions {
            isFeedOpen = true
            bench.core.subscribedToSessions(streamTime: CoreBench.streamTime(bench.now), at: bench.moment)
            sessionEvents = sessions.opening(at: bench.now)
        } else if isFeedOpen, sessionEvents.isEmpty {
            sessionEvents = sessions.events(at: bench.now, &random)
        }
        while !sessionEvents.isEmpty, bench.core.canReadSessions {
            bench.tell(sessionEvents.removeFirst())
        }
    }

    // MARK: - What happens

    private mutating func happen(_ event: Event) {
        happened[event, default: 0] += 1
        switch event {
        case .slowStore:
            if bench.storeAnswers {
                bench.storeAnswers = false
            } else {
                bench.answerStore()
            }
        case .failingStore:
            bench.sink.failures = [[.writeFailed, .notOpen].randomElement(using: &random) ?? .notOpen]
        case .endedStream:
            providers.keys.randomElement(using: &random).map { endStream($0) }
        case .newBrowsers:
            hasNewBrowsers = true
            bench.core.use(bench.core.browsers == Self.longerList ? MadeProcess.browsers : Self.longerList)
        case .crash:
            crash()
        case .erase:
            erase()
        }
    }

    mutating func endStream(_ source: ConnectionProviderID) {
        guard providers[source]?.isSubscribed == true else { return }
        providers[source]?.endStream()
        bench.core.streamEnded(source)
        if bench.core.lanes[source]?.run == nil {
            // Its first opening was not applied: nothing of it is held or stored, and nothing says it was.
            ledgers[source]?.forget()
        }
        subscribeAt[source] = bench.now + 1
    }

    private mutating func crash() {
        checkSteps()
        lostToRoom += bench.core.counts.farEndsNotKept.roomLimit
        for source in providers.keys {
            providers[source]?.endStream()
            violations += providers[source]?.violations.count ?? 0
            flows[source] = flows[source]?.map { flow in
                var flow = flow
                flow.flow.number += 10000
                return flow
            }
        }
        past.formUnion(bench.sink.rows.keys)
        sessions.stop(bench.sink.sessions)
        closeFeed()
        bench.crash(for: random.seconds(1 ... 20))
        // The store may take its time at a start too, which must hold back what rests on what it says first.
        bench.storeAnswers = !random.oneIn(3)
        start()
    }

    private mutating func erase() {
        // The erase waits for the step under way, and then for the readers to stop.
        bench.answerStore()
        checkSteps()
        #expect(bench.sink.refusals.isEmpty, "seed \(seed)")
        for source in providers.keys {
            endStream(source)
            ledgers[source]?.erase(at: bench.now)
        }
        sessions.erase()
        closeFeed()
        past = []
        opened = [:]
        checkedBatches = 0
        bench.sink.erase()
        bench.core.erase(at: bench.moment)
    }

    private mutating func closeFeed() {
        isFeedOpen = false
        sessionEvents = []
    }

    /// Sight quits in the middle of it, orderly.
    mutating func quit() {
        bench.sink.failures = []
        bench.answerStore()
        for source in providers.keys {
            endStream(source)
        }
        bench.quit()
        checkSteps()
    }
}

// MARK: - Making it

private extension FlowWorld {
    static func processes(_ random: inout SeededGenerator) -> [WorldProcess] {
        (100 ..< Int32(114)).map { pid in
            // Two renamed copies at the least, whose signatures come late: the rarest case to be put right in time.
            let drawn = WorldProcess.Kind.allCases.randomElement(using: &random) ?? .app
            var process = WorldProcess(pid < 102 ? .renamed : drawn, pid)
            let known: Double? = switch Int.random(in: 0 ..< 10, using: &random) {
            case 0: nil
            case 1 ... 4: random.seconds(0 ... length)
            default: 0
            }
            process.made.knownAt = known
            let isSignedLate = random.oneIn(2) || process.kind == .renamed
            process.made.signedAt = random.oneIn(6) ? nil : (known ?? 0) + (isSignedLate ? random.seconds(0 ... 40) : 0)
            process.made.exitAt = random.oneIn(4) ? random.seconds(0 ... length) : nil
            return process
        }
    }

    static func flows(
        of processes: [WorldProcess],
        _ source: ConnectionProviderID,
        from first: Int,
        _ random: inout SeededGenerator
    ) -> [WorldFlow] {
        (1 ... 90).map { number in
            let process = random.oneIn(20) ? nil : processes.randomElement(using: &random)
            let opens = random.seconds(0 ... length)
            let blink = opens + random.seconds(0 ... 30)
            return WorldFlow(
                flow: MadeFlow(first + number, process?.made, source: source),
                opens: opens,
                closes: opens + (random.oneIn(3) ? 1000 : random.seconds(0.25 ... 60)),
                blinks: random.oneIn(4) ? blink ..< blink + 12 : 0 ..< 0,
                farEndKnown: random.oneIn(6) ? opens + random.seconds(0 ... 20) : 0
            )
        }
    }
}
