// SPDX-License-Identifier: Apache-2.0

import Dispatch
import Foundation
import Testing

/// Time for what the system does in the tests' process in the background.
///
/// That work and the tests off the main actor share one pool of threads, about one for each core. While those tests
/// keep every core busy it does not begin, for seconds on a machine with few cores, and a test on the main actor goes
/// on without it.
enum SpareTime {
    /// Waits until a piece of work of the lowest priority has had 10 ms of a core in that pool, so work that was asked
    /// for before it has had its turn. On a quiet Mac that is about as long; on a busy one it is as long as it takes.
    ///
    /// A quarter of an hour without a turn is no slow machine but a pool that is stuck: the tests that hold the pool
    /// run for a few minutes at most, and the step that runs these tests ends after 65. Then it records an issue
    /// that says so and gives `false`, and the test goes no further: what it would find is not the product's.
    static func wait(atMost limit: TimeInterval = 900, sourceLocation: SourceLocation = #_sourceLocation) -> Bool {
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .background).async {
            let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            while clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start < 10_000_000 {}
            done.signal()
        }
        let isServed = done.wait(timeout: .now() + limit) == .success
        if !isServed {
            Issue.record(
                """
                cannot tell: work of the lowest priority got no 10 ms of a core in \(Int(limit)) s, so what the \
                system does in the background, as SwiftUI's settling, may have had no turn either
                """,
                sourceLocation: sourceLocation
            )
        }
        return isServed
    }
}

struct SpareTimeTests {
    @Test func `a wait that is not served says so`() {
        withKnownIssue { #expect(!SpareTime.wait(atMost: 0)) } matching: { issue in
            issue.comments.contains { $0.rawValue.hasPrefix("cannot tell: work of the lowest priority") }
        }
    }
}
