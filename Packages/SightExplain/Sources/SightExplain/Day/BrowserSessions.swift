// SPDX-License-Identifier: Apache-2.0

import SightCore
import Synchronization

/// All cursors and windows of one day share this set. Publish additions before returning a telling,
/// even one that will be dropped. A reset also excludes answers still in flight.
public final class BrowserSessions: Sendable {
    private let state = Mutex((day: 0, ids: Set<SessionID>()))
    private struct Page {
        weak var owner: AnyObject?
        let withdraw: @MainActor () -> Task<Void, Never>?
    }

    @MainActor private var pages: [ObjectIdentifier: Page] = [:]

    public init() {}

    public var ids: Set<SessionID> {
        state.withLock { $0.ids }
    }

    var day: Int {
        state.withLock { $0.day }
    }

    public func beginAgain() {
        state.withLock {
            $0.day += 1
            $0.ids = []
        }
    }

    @MainActor
    public func watch<Owner: AnyObject>(
        _ owner: Owner, change: @escaping @MainActor (Owner) -> Task<Void, Never>?
    ) {
        pages = pages.filter { $0.value.owner != nil }
        pages[ObjectIdentifier(owner)] = Page(owner: owner) { [weak owner] in owner.flatMap(change) }
    }

    public func include(_ sessions: Set<SessionID>, of day: Int? = nil) async {
        guard !sessions.isEmpty else { return }
        let changed = state.withLock {
            guard day == nil || day == $0.day, !sessions.isSubset(of: $0.ids) else { return false }
            $0.ids.formUnion(sessions)
            return true
        }
        if changed {
            await withdraw()
        }
    }

    /// Drop every published page in the same main-actor turn, then wait for caches to be cleared.
    @MainActor
    private func withdraw() async {
        let work = pages.values.compactMap { $0.withdraw() }
        for task in work {
            await task.value
        }
    }
}
