// SPDX-License-Identifier: Apache-2.0

// The spike's filter is watch-only by construction. A build without the condition below stops here, so no build of
// these sources can exist that was not made watch-only. Scripts/check-watch-only fails if this guard is missing, and
// if any source in this folder names a verdict that can stop a flow.
#if !SIGHT_WATCH_ONLY
    #error("Spike S1's filter is watch-only: build it with SIGHT_WATCH_ONLY in SWIFT_ACTIVE_COMPILATION_CONDITIONS.")
#endif

/// The only verdicts the spike's filter can give a new flow. There is one.
enum WatchVerdict: Sendable, Equatable, CaseIterable {
    /// Let the flow go, and report it when it closes.
    case allow
}

/// How the spike's filter decides: it does not. Whatever a flow is, the answer is to allow it.
enum WatchRule {
    /// The verdict for a new flow. A pure function of nothing: the facts are taken only so that a test can show that no
    /// fact changes the answer.
    static func verdict(for _: NewFlow) -> WatchVerdict {
        .allow
    }
}
