// SPDX-License-Identifier: Apache-2.0

import AppKit
import SightPresentation

/// Follows the main thread's turns while the hold prompt's window is up (docs/engineering/views.md §12.12). It says
/// when a turn ends, which is when what changed is drawn, and knows how old a press is that is handled late.
///
/// A main thread that is busy draws nothing and handles no click. Both would be taken off the second a person has to
/// read what they answer, so `HoldPromptFeed` starts that second at the drawing and judges a press by when it was made.
@MainActor
final class HoldPromptTurns {
    /// Until the window is on its way every press is as old as can be, and none counts.
    private var time = HoldPressTime(at: 0)
    private var observer: CFRunLoopObserver?

    /// Called as a turn ends, before the main thread waits.
    var onEnd: (() -> Void)?

    /// How many microseconds ago the press that is being handled was made (`HoldPressTime.age`).
    var pressAge: Int64 {
        time.age(at: Self.now)
    }

    /// The clock of an event's `timestamp`.
    private static var now: TimeInterval {
        ProcessInfo.processInfo.systemUptime
    }

    /// Starts afresh, with the window on its way to the screen.
    func start() {
        time = HoldPressTime(at: Self.now)
        guard observer == nil else { return }
        let activities: CFRunLoopActivity = [.beforeWaiting, .afterWaiting, .exit]
        // Last of all in its turn, in every mode the main thread waits in for the person.
        let made = CFRunLoopObserverCreateWithHandler(nil, activities.rawValue, true, .max) { [weak self] _, activity in
            // Called on the main thread, whose run loop it is added to.
            MainActor.assumeIsolated {
                self?.reached(activity)
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), made, .commonModes)
        observer = made
    }

    /// Stops, with the window gone.
    func stop() {
        observer.map(CFRunLoopObserverInvalidate)
        observer = nil
    }

    /// Takes a mouse event of the window's, before the window handles it.
    func saw(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown: time.buttonWentDown(at: event.timestamp)
        case .leftMouseUp: time.buttonWentUp()
        default: break
        }
    }

    private func reached(_ activity: CFRunLoopActivity) {
        if activity == .afterWaiting {
            time.threadWoke(at: Self.now)
            return
        }
        onEnd?()
        if activity == .beforeWaiting {
            // As the button is now, wherever the pointer is: a scroller of the prompt's keeps the event that would say.
            time.threadWaits(at: Self.now, isButtonDown: NSEvent.pressedMouseButtons & 1 == 1)
        }
    }
}
