// SPDX-License-Identifier: Apache-2.0

import SightExplain

/// The first run: whether its window opens, which screen it shows, and when it is done (M1-16).
///
/// It is done when the person leaves the last screen, by "Done" or by closing the window there. Closed on an earlier
/// screen it comes back at the next start. The app holds one, reports what happens and does what it returns, so the
/// rules are tested without a window, a preference or an updater.
///
/// **The updater waits for it.** Sparkle asks for updates at once when it is first started, and Sight sends nothing by
/// itself before a person has been told: `mayStartUpdater` says when they have been. A person's own press of "Check
/// now", or of the switch in Settings, starts it before that too, and is not asked about here.
public struct FirstRunFlow: Sendable, Equatable {
    /// The name under which the app keeps, in its own settings, which first run is done.
    public static let key = "FirstRun.finished"

    /// The number kept under it for the screens of 1.0. A version that adds screens keeps a higher one, and can tell
    /// from this one which of them a person has not met.
    public static let current = 1

    /// Something that happened to the window.
    public enum Event: Sendable, Hashable, CaseIterable {
        /// The button that goes on was pressed: "Start", "Continue", or "Done" on the last screen.
        case forward
        /// "Back" was pressed.
        case back
        /// The window closed, whatever closed it.
        case closed
    }

    /// What the app is to do.
    public enum Action: Sendable, Hashable {
        /// Close the window, and report that it closed.
        case closeWindow
        /// Keep this number under `FirstRunFlow.key`.
        case keep(Int)
        /// Start the updater, which asks for updates at once.
        case startUpdater
    }

    /// What the last screen offers.
    public enum Offer: Sendable, Hashable {
        /// The switch for opening at login, and the one for updates where this copy asks for them.
        case switches(updates: Bool)
        /// Neither, since Sight runs from a place that does not last: a line that says to move it first.
        case moveToApplications
    }

    /// The screen shown, or `nil` when the window is not open.
    public private(set) var screen: FirstRunScreen?

    /// What to do at the start, in order, besides opening the window where there is a screen.
    public let actionsAtStart: [Action]

    /// Whether Sight may start the updater by itself: a copy that asks for updates, on this Mac, in a place that lasts,
    /// whose person has been told what a check says. What a person asks for in Settings needs no leave from here.
    public var mayStartUpdater: Bool {
        isDone && start.mode == .live && start.isInPlaceThatLasts && start.asksForUpdates
    }

    /// What was known at the start.
    let start: FirstRunStart

    /// Whether the person has been through the first run, in this run of the app or before.
    private var isDone: Bool

    /// Works out from what is known at a start whether the first run is shown.
    ///
    /// Opening at login counts as having been through it, though nothing was kept: the switch for it stands beside the
    /// one for updates, here and in Settings. And a login then opens no window, as that switch says. The number is
    /// kept there and then, so that turning the switch off some day does not bring the first run back.
    ///
    /// Where the screens are not true of live mode yet, a live start shows none of them, keeps nothing and starts
    /// nothing, whatever is known, so that whoever ran such a build is still told by the first one that can.
    public init(_ start: FirstRunStart) {
        self.start = start
        isDone = start.isTrueOfLiveMode && (start.isKept || start.opensAtLogin)
        switch start.mode {
        case .live:
            screen = isDone || !start.isTrueOfLiveMode ? nil : .welcome
            actionsAtStart = isDone ? Self.actionsOnceDone(start) : []
        case let .demo(isAskedFor):
            screen = isAskedFor ? .welcome : nil
            actionsAtStart = []
        }
    }

    /// What the last screen offers. Demo mode shows both switches, which can't be used there.
    public var offer: Offer {
        switch start.mode {
        case .demo: .switches(updates: true)
        case .live: start.isInPlaceThatLasts ? .switches(updates: start.asksForUpdates) : .moveToApplications
        }
    }

    /// Takes one event, and says what the app is to do, in order.
    public mutating func handle(_ event: Event) -> [Action] {
        guard let current = screen else { return [] }
        switch event {
        case .forward:
            guard let next = current.next else { return [.closeWindow] }
            screen = next
            return []
        case .back:
            screen = current.previous ?? current
            return []
        case .closed:
            screen = nil
            guard current.next == nil, start.mode == .live else { return [] }
            isDone = true
            return Self.actionsOnceDone(start)
        }
    }

    /// What follows once the person has been through the first run. From a place that does not last nothing does, or
    /// the copy that is moved to Applications would never ask.
    private static func actionsOnceDone(_ start: FirstRunStart) -> [Action] {
        guard start.isInPlaceThatLasts else { return [] }
        return (start.isKept ? [] : [.keep(current)]) + (start.asksForUpdates ? [.startUpdater] : [])
    }
}
