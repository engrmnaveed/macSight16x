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

/// The filter's answer to a chunk of a flow's data, in a data mode (`ModeInForce.step`). Both answers let every byte
/// go.
enum DataStep: Sendable, Equatable {
    /// Pass every byte shown, and show the filter the next `peek` bytes.
    case passAll(peek: PeekSize)
    /// Allow the rest of the flow, and watch it no more: the answer of the complete callbacks, and of a chunk that the
    /// mode in force no longer watches.
    case allowRest
}

/// The two numbers of a verdict that passes a chunk of data: every byte the filter was shown passes, and then it is
/// shown the next `seeing` bytes, a fixed size of at most 1 MiB (`PeekSize`). Filter/DataVerdicts.swift hands these
/// two numbers to the system, and nothing else.
struct ChunkAnswer: Sendable, Equatable {
    /// The bytes that pass: all of those shown.
    let passing: Int
    /// The bytes the filter is shown next.
    let seeing: Int

    /// The answer to a chunk of `count` bytes, with the next `peek` asked for.
    init(shown count: Int, peek: PeekSize) {
        passing = count
        seeing = peek.bytes
    }
}
