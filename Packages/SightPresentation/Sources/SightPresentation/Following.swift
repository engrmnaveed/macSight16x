// SPDX-License-Identifier: Apache-2.0

import Observation

/// Hands a choice on to what follows it: at once, and again each time it changes, for as long as this is kept.
///
/// It joins the settings to what is not a view, such as the menu bar's meter. Changes made in one turn of the main
/// thread are handed on as one, the latest.
@MainActor
public final class Following<Value: Equatable & Sendable> {
    private let read: @MainActor () -> Value
    private let take: @MainActor (Value) -> Void
    private var last: Value?

    /// Reads a value from something observable, and hands it to `take` before this returns.
    public init(_ read: @escaping @MainActor () -> Value, take: @escaping @MainActor (Value) -> Void) {
        self.read = read
        self.take = take
        follow()
    }

    private func follow() {
        let value = withObservationTracking {
            read()
        } onChange: { [weak self] in
            // It is told before the change is made, so the value is read in the next turn.
            Task { @MainActor [weak self] in self?.follow() }
        }
        guard value != last else { return }
        last = value
        take(value)
    }
}
