// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
import SightExplain
import SightFlows
import SightStore
import Synchronization

/// A reading can outlive the wait for it, even the database. It can never write. Replay these exact answers
/// to the list maker only when the owner accepts the reading. Paths compare by their bytes.
struct BrowserLook: InstalledApps {
    let shipped: ShippedLists
    let turn: FlowHold?
    let named: DefaultBrowser
    var found: [Data: InstalledApp] = [:]
    var installed: [Data: [InstalledApp]] = [:]

    func defaultBrowser() async -> DefaultBrowser {
        named
    }

    func copies(of identifier: ObservedString) async -> [InstalledApp] {
        installed[Data(identifier.untrusted.utf8)] ?? []
    }

    func currentApp(at place: ObservedString) async -> InstalledApp? {
        found[Data(place.untrusted.utf8)]
    }
}

struct LiveLists: Sendable {
    let store: LiveStore
    let answers: ProgramAnswerStore
    let made: MadeBrowserList
    let turn: FlowHold?

    var matcher: AgentMatcher {
        made.pair.checkedMatcher
    }

    var agents: FlowAgents {
        FlowAgents(matcher.registry.entries.compactMap { entry in
            SessionKind(registry: entry.kind).map { (key: entry.key, agent: FlowAgent(kind: $0, name: entry.name)) }
        })
    }
}

extension RealParts {
    func defaultBrowser() async -> DefaultBrowser {
        await apps.defaultBrowser()
    }

    func differs(_ named: DefaultBrowser, in store: LiveStore, refreshing: Bool) -> Bool {
        store.state.withLock { state in
            guard !state.stopped else { return false }
            if !refreshing, same(named, as: state.last),
               store.flows.hold != nil || state.made?.hadLimitedCheck == false
            {
                return false
            }
            state.last = named
            state.pending = named
            if case let .app(found) = named, BrowserApp(found) != nil {
                state.noticed.append(found)
            }
            return true
        }
    }

    private func same(_ named: DefaultBrowser, as earlier: DefaultBrowser?) -> Bool {
        guard named == earlier else { return false }
        switch (named, earlier) {
        case let (.app(now), .app(old)): return now.place.untrusted.utf8.elementsEqual(old.place.untrusted.utf8)
        case let (.gone(now), .gone(old)): return now.untrusted.utf8.elementsEqual(old.untrusted.utf8)
        default: return true
        }
    }

    func readLists(in store: LiveStore, asking: @Sendable () async -> DefaultBrowser?) async -> BrowserLook? {
        let turn = store.flows.hold
        let pending = store.state.withLock { state in
            store.flows.hold === turn ? state.pending.take() : nil
        }
        let bytes = files()
        guard let shipped = ShippedLists(registry: bytes.registry, browsers: bytes.browsers),
              shipped.pair.refusal == nil, !shipped.browsers.entries.isEmpty,
              let kept = try? await store.persons.browsers() else { return nil }
        let named: DefaultBrowser
        if let pending {
            named = pending
        } else {
            guard let answer = await asking() else { return nil }
            named = answer
        }
        var look = BrowserLook(shipped: shipped, turn: turn, named: named)
        var identifiers = shipped.browsers.entries.filter { $0.kind == .browser }
            .compactMap { $0.programs.first?.signingIdentifier }
        var known = kept.map(\.app)
        known += store.state.withLock(\.noticed).compactMap { same(.app($0), as: named) ? nil : BrowserApp($0) }
        for place in known.map(\.place) {
            guard let app = await apps.currentApp(at: place) else { continue }
            look.found[Data(place.untrusted.utf8)] = app
        }
        known += look.found.values.compactMap { BrowserApp($0) }
        if case let .app(app) = named, let browser = BrowserApp(app) {
            known.append(browser)
        }
        for app in known {
            guard let signature = app.signature, signature.teamIdentifier != nil else { continue }
            identifiers.append(ObservedString(signature.signingIdentifier))
        }
        for identifier in identifiers {
            let key = Data(identifier.untrusted.utf8)
            if look.installed[key] == nil {
                look.installed[key] = await apps.copies(of: identifier)
            }
        }
        return look
    }

    func save(_ reading: BrowserLook, in store: LiveStore) async -> LiveLists? {
        let current: @Sendable () -> Bool = {
            store.state.withLock { !$0.stopped && store.flows.hold === reading.turn }
        }
        guard current(), let answers = store.answers else { return nil }
        let keeper = PersonsBrowserStore(database: store.flows.database, clock: storeClock, admitting: current)
        guard let count = await keepNoticed(in: store, by: keeper, reading: reading) else { return nil }
        let maker = BrowserListMaker(shipped: reading.shipped, persons: keeper, apps: reading)
        guard let made = try? await maker.make(), made.list.canRecord, current() else { return nil }
        store.state.withLock {
            guard !$0.stopped, $0.pending == nil, store.flows.hold === reading.turn else { return }
            $0.noticed.removeFirst(count)
            $0.copies = BrowserLook(shipped: reading.shipped, turn: nil, named: .notNamed, installed: reading.installed)
            $0.last = reading.named
            $0.clearing.formUnion(made.apps.filter(\.isNew).map(\.id))
            $0.made = made
        }
        return LiveLists(store: store, answers: answers, made: made, turn: reading.turn)
    }

    /// The hold used for saving the list has ended. Check again inside the writer in case another began.
    /// On failure the next change or start sees the earlier number and tries again.
    func noteOwnList(in store: LiveStore) async {
        guard let copies = store.state.withLock({ $0.made?.earlierOwnList == nil ? nil : $0.copies }) else { return }
        let keeper = PersonsBrowserStore(database: store.flows.database, clock: storeClock) {
            store.state.withLock { !$0.stopped && store.flows.givesFarEnds }
        }
        try? await BrowserListMaker(shipped: copies.shipped, persons: keeper, apps: copies).noteOwnListUsed()
    }

    /// A check has already seen these apps, even if its reading was superseded. Let the usual maker exclude
    /// Sight's own browsers. At quit use the last known copies without waiting for another system call.
    func keepNoticed(in store: LiveStore, by keeper: PersonsBrowserStore, reading: BrowserLook? = nil) async -> Int? {
        let noticed = store.state.withLock(\.noticed)
        let copies = reading ?? store.state.withLock(\.copies)
        for app in noticed where !same(.app(app), as: reading?.named) {
            if let copies {
                let look = BrowserLook(
                    shipped: copies.shipped, turn: nil, named: .app(app), installed: copies.installed
                )
                let maker = BrowserListMaker(shipped: copies.shipped, persons: keeper, apps: look)
                guard await (try? maker.make()) != nil else { return nil }
            } else if let browser = BrowserApp(app) {
                guard await (try? keeper.keep(browser, as: .defaultBrowser)) != nil else { return nil }
            }
        }
        return noticed.count
    }

    func holdWriting(in store: LiveStore?) {
        guard let store else { return }
        _ = store.flows.holdWriting()
        store.state.withLock { $0.days = nil }
    }

    func failedAttempt(in store: LiveStore?) {
        if let store, let turn = store.flows.hold {
            store.flows.failedAttempt(turn)
        }
    }

    func change(_ pipeline: FlowPipeline, _ sessions: AnsweredSessions, to lists: LiveLists) async -> Bool {
        guard let turn = lists.turn, lists.store.flows.hold === turn else { return false }
        await pipeline.change(to: lists.made.list, agents: lists.agents, during: turn) {
            await sessions.replaceRegistry(lists.matcher)
        }
        return true
    }

    func goOnWriting(_ pipeline: FlowPipeline, by lists: LiveLists) async -> Bool {
        guard let turn = lists.turn else { return false }
        await pipeline.writeWhatWaits(atMost: .seconds(30))
        guard await pipeline.goOnWriting(after: turn) else { return false }
        lists.store.state.withLock { $0.clearing.removeAll() }
        return true
    }
}

extension LiveStore {
    var removable: [PersonsBrowserID] {
        state.withLock { $0.made?.apps.filter { $0.reason != .isDefault }.map(\.id) ?? [] }
    }
}

enum BrowserEdit: Equatable, Sendable {
    case applied
    case saved
    case busy
    case refused(BrowserListRefusal)

    var refusal: BrowserListRefusal? {
        switch self {
        case .applied, .saved: nil
        case .busy: .notSaved
        case let .refused(reason): reason
        }
    }
}

extension LiveWiring where Parts == RealParts {
    func addBrowser(_ found: InstalledApp) async -> BrowserEdit {
        guard let store = started.store, let app = BrowserApp(found) else { return .refused(.notSaved) }
        if let refusal = refusal(of: found) {
            return .refused(refusal)
        }
        return await editBrowser { keeper in
            guard let kept = try? await keeper.keep(app, as: .added) else { return false }
            _ = store.state.withLock { $0.clearing.insert(kept.id) }
            return true
        }
    }

    func takeOffBrowser(_ id: PersonsBrowserID) async -> BrowserEdit {
        guard deletion == nil, edit == nil, standing != .over else { return .busy }
        // A quick undo must not make an addition disappear before the promised clearing.
        let end = parts.elapsed() + Self.listsLimit
        while turnsUnderWay > 0, let turn = latestTurn {
            guard standing != .over, await parts.value(of: turn, until: end) != nil else { return .busy }
        }
        guard !checking, deletion == nil else { return .busy }
        await checkDefaultBrowser()
        guard let store = started.store, !changes.isOwed, store.flows.givesFarEnds, !checking,
              !changes.defaultUnknown, id.rawValue > 0 else { return .busy }
        guard let app = store.state.withLock({ $0.made?.apps.first { $0.id == id } }) else { return .applied }
        if app.reason == .isDefault {
            return .refused(.isDefault(app.app.name))
        }
        return await editBrowser { keeper in
            await (try? keeper.takeOff(id)) != nil
        }
    }

    /// Close before the edit. Announce only once the save has ended, reloading even after a refusal.
    private func editBrowser(_ work: @escaping @Sendable (PersonsBrowserStore) async -> Bool) async -> BrowserEdit {
        guard let store = started.store, standing != .over, edit == nil, deletion == nil,
              !applying, started.pipeline != nil else { return .busy }
        parts.holdWriting(in: store)
        changed()
        let turn = store.flows.hold
        let keeper = PersonsBrowserStore(database: store.flows.database, clock: parts.storeClock) {
            store.state.withLock { !$0.stopped && store.flows.hold === turn }
        }
        let task = Task { await work(keeper) }
        edit = task
        let saved = await task.value
        edit = nil
        let applied = await listsChanged()
        guard saved else { return .refused(.notSaved) }
        return applied ? .applied : .saved
    }
}
