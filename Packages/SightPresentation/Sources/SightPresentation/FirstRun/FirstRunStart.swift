// SPDX-License-Identifier: Apache-2.0

/// What is known when the app starts, by which `FirstRunFlow` decides whether the first run is shown (M1-16).
public struct FirstRunStart: Sendable, Equatable {
    /// What Sight runs on.
    public enum Mode: Sendable, Hashable {
        /// This Mac.
        case live
        /// Sample data. The first run is shown only when a launch argument asks for it, and changes nothing.
        case demo(isAskedFor: Bool)
    }

    /// What Sight runs on.
    public let mode: Mode

    /// Whether live mode does what the screens say of it: it keeps a record, and Settings has the place where the
    /// record can be deleted. Until it does, a live start shows nothing and counts nobody as told.
    public let isTrueOfLiveMode: Bool

    /// The number kept under `FirstRunFlow.key`, or `nil` when there is none, or none that can be read. Below
    /// `FirstRunFlow.current` the window was opened before and the first run was not finished.
    public let kept: Int?

    /// Whether macOS says that Sight opens at login.
    public let opensAtLogin: Bool

    /// Whether Sight runs from a place that lasts. A disk image is not one.
    public let isInPlaceThatLasts: Bool

    /// Whether this copy asks for updates. One built from source doesn't.
    public let asksForUpdates: Bool

    /// Makes what is known at a start.
    public init(
        mode: Mode, isTrueOfLiveMode: Bool, kept: Int?, opensAtLogin: Bool, isInPlaceThatLasts: Bool,
        asksForUpdates: Bool
    ) {
        self.mode = mode
        self.isTrueOfLiveMode = isTrueOfLiveMode
        self.kept = kept
        self.opensAtLogin = opensAtLogin
        self.isInPlaceThatLasts = isInPlaceThatLasts
        self.asksForUpdates = asksForUpdates
    }

    /// Whether the first run was kept as done, for this version's screens or a later one's.
    var isKept: Bool {
        kept.map { $0 >= FirstRunFlow.current } ?? false
    }
}
