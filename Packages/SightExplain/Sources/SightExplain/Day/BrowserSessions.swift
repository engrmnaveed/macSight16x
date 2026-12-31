// SPDX-License-Identifier: Apache-2.0

import SightCore
import Synchronization

/// All cursors and windows of one day share this set. Publish additions before returning a telling,
/// even one that will be dropped. A reset also excludes answers still in flight.
public final class BrowserSessions: Sendable {
    private let state = Mutex((day: 0, ids: Set<SessionID>()))
    private struct Page: Sendable {
        let alive: @Sendable () -> Bool
        let withdraw: @Sendable () async -> Void
    }

    private let pages = Mutex<[ObjectIdentifier: Page]>([:])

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

    public func watch<Owner: AnyObject & Sendable>(
        _ owner: Owner, change: @escaping @Sendable (Owner) async -> Void
    ) {
        let page = Page(alive: { [weak owner] in owner != nil }, withdraw: { [weak owner] in
            guard let owner else { return }
            await change(owner)
        })
        pages.withLock {
            $0 = $0.filter { $0.value.alive() }
            $0[ObjectIdentifier(owner)] = page
        }
    }

    public func include(_ sessions: Set<SessionID>, of day: Int? = nil) async {
        guard !sessions.isEmpty else { return }
        let changed = state.withLock {
            guard day == nil || day == $0.day, !sessions.isSubset(of: $0.ids) else { return false }
            $0.ids.formUnion(sessions)
            return true
        }
        guard changed else { return }
        // The shared set already bars publication. Clear independent caches concurrently.
        await withTaskGroup(of: Void.self) { group in
            for page in pages.withLock({ Array($0.values) }) {
                group.addTask { await page.withdraw() }
            }
        }
    }
}
