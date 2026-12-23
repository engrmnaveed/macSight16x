// SPDX-License-Identifier: Apache-2.0

/// The deadline of the store's reads, passed when a test says so and never by a clock: it takes the place of
/// `SystemHistoryReader.wait`, in every `SystemWorld` too, so a read that a test holds is never overdue on its own on a
/// busy Mac. As with the real wait, cancelling a wait's task ends it.
actor FixtureDeadline {
    private var waits: [AsyncStream<Void>.Continuation] = []
    private var beginnings: [(count: Int, waiter: AsyncStream<Void>.Continuation)] = []

    /// How long each read's answer was to be awaited, in the order the waits began.
    private(set) var lengths: [Duration] = []

    /// Waits until the test passes the deadline, or the waiting task is cancelled.
    func wait(_ length: Duration) async {
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        waits.append(continuation)
        lengths.append(length)
        let ready = beginnings.filter { $0.count <= lengths.count }
        beginnings.removeAll { $0.count <= lengths.count }
        for entry in ready {
            entry.waiter.finish()
        }
        for await _ in stream {}
    }

    /// Passes the deadline of every wait begun, once `count` have begun in all.
    func pass(ofRead count: Int = 1) async {
        if lengths.count < count {
            let (stream, continuation) = AsyncStream<Void>.makeStream()
            beginnings.append((count, continuation))
            for await _ in stream {}
        }
        for wait in waits {
            wait.finish()
        }
        waits = []
    }
}
