// SPDX-License-Identifier: Apache-2.0

import Foundation

/// When the press that is being handled in the hold prompt's window was made, for all the app can know
/// (docs/engineering/views.md §12.12). The app's main thread can be busy between a press and its handling, and the
/// person had read no more by then than when they pressed.
///
/// - **A click** was made when the mouse button went down for it. Its event says when (`NSEvent.timestamp`).
/// - **A press with no click behind it**, as one of VoiceOver, Voice Control or Switch Control, brings no time. It
///   cannot be older than the stretch of work the main thread is in: had it come before the last rest, that rest would
///   have ended with it. When in that stretch it was made is not known, so it is taken to be as old as the stretch, and
///   is never judged more kindly than a click. The same goes for an event whose time cannot be right.
///
/// It has no clock and no window. Every reading is on the clock of `NSEvent.timestamp`: the seconds the Mac has been
/// awake since it started (`ProcessInfo.systemUptime`).
public struct HoldPressTime: Sendable, Equatable {
    /// How long the main thread must have waited for that to be a rest: five milliseconds. A shorter wait is one that
    /// found something waiting already.
    static let rest: TimeInterval = 0.005

    /// When the mouse button went down in the window, until the window is told that it went up. Whatever is pressed
    /// while it is held is judged by it.
    private var down: TimeInterval?
    /// Whether the main thread has rested with the button up since, and the window was not told.
    private var isLetGo = false
    /// When it went down for the click whose end is being handled.
    private var click: TimeInterval?

    /// Since when the main thread has worked without a rest.
    private var busySince: TimeInterval
    /// Since when it has waited, while it does.
    private var waitsSince: TimeInterval?
    /// Whether the button was held down as it began to.
    private var wasButtonDown = false

    /// Starts with the window on its way to the screen.
    public init(at now: TimeInterval) {
        busySince = now
    }

    /// The mouse button went down in the window, by its event's time.
    public mutating func buttonWentDown(at time: TimeInterval) {
        down = time
        isLetGo = false
        click = nil
    }

    /// The mouse button went up. A control acts on that at once or a turn later, so the click is remembered until the
    /// main thread rests.
    public mutating func buttonWentUp() {
        click = down
        down = nil
    }

    /// The main thread has nothing more to do and waits, with the mouse button held down or not.
    public mutating func threadWaits(at now: TimeInterval, isButtonDown: Bool) {
        waitsSince = now
        wasButtonDown = isButtonDown
    }

    /// The main thread goes on.
    ///
    /// What it handles after a rest was pressed after that rest began. If the button was up by then, no press but the
    /// end of that very click is judged by it any longer. The window may never be told of that end: a scroller follows
    /// the mouse in a loop of its own and takes the event. If it is still on its way, it is dated by its button.
    public mutating func threadWoke(at now: TimeInterval) {
        guard let start = waitsSince else { return }
        waitsSince = nil
        guard now - start >= Self.rest else { return }
        busySince = now
        click = nil
        if !wasButtonDown {
            isLetGo = true
        }
    }

    /// How long ago the press that is being handled was made, in microseconds: at the most, where that is not known.
    public func age(at now: TimeInterval) -> Int64 {
        guard let made = click ?? (isLetGo ? nil : down), made > 0, made <= now else {
            return Self.microseconds(now - busySince)
        }
        return Self.microseconds(now - made)
    }

    /// Rounded up, since a press that seems older is the stricter reading.
    private static func microseconds(_ time: TimeInterval) -> Int64 {
        Int64(exactly: (time * 1_000_000).rounded(.up)).map { max(0, $0) } ?? .max
    }
}
