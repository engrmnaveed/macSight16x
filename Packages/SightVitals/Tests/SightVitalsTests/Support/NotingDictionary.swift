// SPDX-License-Identifier: Apache-2.0

import Foundation
import Synchronization

/// A dictionary that notes every key it is asked for, and whether anything walked the whole of it: how the tests hold
/// the readers of undocumented keys to the ones the project allows.
///
/// Unchecked because the values are of any type. They are set once, before the dictionary is handed to a reader, and
/// the notes are behind a lock.
final class NotingDictionary: NSDictionary, @unchecked Sendable {
    private struct Notes {
        var asked: [String] = []
        var wasWalked = false
    }

    private var values: [String: Any] = [:]
    private let notes = Mutex(Notes())

    convenience init(noting values: [String: Any]) {
        self.init()
        self.values = values
    }

    /// Every key asked for, in order, once for each time.
    var asked: [String] {
        notes.withLock { $0.asked }
    }

    /// Whether anything listed the keys.
    var wasWalked: Bool {
        notes.withLock { $0.wasWalked }
    }

    override var count: Int {
        values.count
    }

    override func object(forKey key: Any) -> Any? {
        guard let key = key as? String else { return nil }
        notes.withLock { $0.asked.append(key) }
        return values[key]
    }

    override func keyEnumerator() -> NSEnumerator {
        notes.withLock { $0.wasWalked = true }
        return (values as NSDictionary).keyEnumerator()
    }
}

extension [String: Any] {
    /// This dictionary with each of these keys as it stands, zero, far above any real figure, of the wrong type and
    /// missing, in every combination, and with nothing in it at all. A reader may ask for a key only because another is
    /// missing or holds something odd, so a test that notes keys reads all of these.
    func inEveryState(of keys: String...) -> [[String: Any]] {
        keys.reduce([self]) { variants, key in
            variants.flatMap {
                [$0, $0.with([key: 0]), $0.with([key: Int.max]), $0.with([key: "text"]), $0.without(key)]
            }
        } + [[:]]
    }
}
