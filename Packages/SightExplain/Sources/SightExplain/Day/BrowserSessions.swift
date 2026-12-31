// SPDX-License-Identifier: Apache-2.0

import SightCore
import Synchronization

/// One owner resets the set before resetting the day's readers. A change immediately makes
/// every earlier edition stale. No read has to wait for a window to refresh.
public final class BrowserSessions: Sendable {
    private let state = Mutex((day: 0, number: 0, ids: Set<SessionID>()))
    private struct Page: Sendable {
        let alive: @Sendable () -> Bool
        let refresh: @MainActor @Sendable () -> Void
    }

    private let pages = Mutex<[ObjectIdentifier: Page]>([:])

    public init() {}

    public static var sampleDay: BrowserSessions {
        BrowserSessions()
    }

    public struct Edition: Sendable {
        fileprivate let owner: BrowserSessions
        public let day: Int
        fileprivate let number: Int
        public let ids: Set<SessionID>

        public var isCurrent: Bool {
            owner.state.withLock { $0.number == number }
        }
    }

    public var edition: Edition {
        state.withLock { Edition(owner: self, day: $0.day, number: $0.number, ids: $0.ids) }
    }

    public var ids: Set<SessionID> {
        edition.ids
    }

    public func beginAgain() {
        state.withLock {
            $0.day += 1
            $0.number += 1
            $0.ids = []
        }
    }

    public func watch<Owner: AnyObject & Sendable>(
        _ owner: Owner, change: @escaping @MainActor @Sendable (Owner) -> Void
    ) {
        let page = Page(alive: { [weak owner] in owner != nil }, refresh: { [weak owner] in
            if let owner {
                change(owner)
            }
        })
        pages.withLock {
            $0 = $0.filter { $0.value.alive() }
            $0[ObjectIdentifier(owner)] = page
        }
    }

    public func include(_ sessions: Set<SessionID>, of day: Int) -> Bool {
        include(sessions, of: day, current: { true })
    }

    func include(_ sessions: Set<SessionID>, of day: Int, current: () -> Bool) -> Bool {
        state.withLock {
            guard day == $0.day, current(), !Task.isCancelled else { return false }
            guard !sessions.isSubset(of: $0.ids) else { return true }
            $0.ids.formUnion(sessions)
            $0.number += 1
            let listeners = pages.withLock { Array($0.values) }
            Task { @MainActor in
                for page in listeners {
                    page.refresh()
                }
            }
            return true
        }
    }
}
