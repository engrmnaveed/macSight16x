// SPDX-License-Identifier: Apache-2.0

import SightCore
import Synchronization

/// Every page of the stored day shares one set. Advancing the day invalidates all
/// replies together, including those in flight when a session becomes known.
public final class BrowserSessions: Sendable {
    private let state = Mutex((day: 0, ids: Set<SessionID>()))
    private struct Page: Sendable {
        let beforePages: Bool
        let alive: @Sendable () -> Bool
        let reset: @MainActor @Sendable (Bool) -> Void
    }

    private let pages = Mutex<[ObjectIdentifier: Page]>([:])
    public let isSample: Bool

    public enum Sample: Sendable {
        case sampleDay
    }

    public init(_ sample: Sample? = nil) {
        isSample = sample != nil
    }

    public struct Edition: Sendable {
        fileprivate let owner: BrowserSessions
        public let day: Int
        public let ids: Set<SessionID>

        public var isCurrent: Bool {
            owner.state.withLock { $0.day == day }
        }

        public func belongs(to set: BrowserSessions) -> Bool {
            owner === set && isCurrent
        }
    }

    public var edition: Edition {
        state.withLock { Edition(owner: self, day: $0.day, ids: $0.ids) }
    }

    public var ids: Set<SessionID> {
        edition.ids
    }

    public func watch<Owner: AnyObject & Sendable>(
        _ owner: Owner, beforePages: Bool = false,
        change: @escaping @MainActor @Sendable (Owner, Bool) -> Void
    ) {
        let page = Page(
            beforePages: beforePages,
            alive: { [weak owner] in owner != nil },
            reset: { [weak owner] keepLook in
                if let owner {
                    change(owner, keepLook)
                }
            }
        )
        pages.withLock {
            $0 = $0.filter { $0.value.alive() }
            $0[ObjectIdentifier(owner)] = page
        }
    }

    @MainActor public func beginAgain() {
        state.withLock {
            $0.day += 1
            $0.ids = []
        }
        reset(keepingLook: false)
    }

    @MainActor public func include(_ sessions: Set<SessionID>, of day: Int) -> Bool {
        guard let changed = learn(sessions, of: day, current: { true }) else { return false }
        if changed {
            reset(keepingLook: true)
        }
        return true
    }

    /// Invalidate before leaving the reader, even when its next step would hit a limit.
    func learn(_ sessions: Set<SessionID>, of day: Int, current: () -> Bool) -> Bool? {
        state.withLock {
            guard day == $0.day, current(), !Task.isCancelled else { return nil }
            guard !sessions.isSubset(of: $0.ids) else { return false }
            $0.ids.formUnion(sessions)
            $0.day += 1
            return true
        }
    }

    @MainActor func reset(keepingLook: Bool, after day: Int? = nil) {
        if let day, edition.day != day + 1 {
            return
        }
        let all = pages.withLock { Array($0.values) }
        for page in all where page.beforePages {
            page.reset(keepingLook)
        }
        for page in all where !page.beforePages {
            page.reset(keepingLook)
        }
    }
}
