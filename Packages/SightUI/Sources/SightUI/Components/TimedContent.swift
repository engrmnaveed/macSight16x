// SPDX-License-Identifier: Apache-2.0

import Foundation
import SwiftUI

/// Content that depends on the time: it is made again with each full minute, since "today" becomes "yesterday" while
/// nothing else changes, and at one more moment where one is named.
///
/// SwiftUI's own `TimelineView` stands still in a window that is not on the screen, so no test could hold what a
/// moment changes.
public struct TimedContent<Content: View>: View {
    private let moment: Date?
    private let now: @MainActor () -> Date
    private let content: (Date) -> Content

    /// Waits. A test's own does not, and notes for how long it was to.
    var wait: @MainActor (TimeInterval) async -> Void = { try? await Task.sleep(for: .seconds($0)) }

    /// The last moment that the content was made again for.
    @State private var tick = Date.distantPast

    /// Makes the view. `moment` is when else than with a minute the content changes, `now` is the clock, and `content`
    /// is given the time it is made for. It has to be something: while there is no content, nothing keeps the time.
    public init(
        againAt moment: Date? = nil,
        now: @escaping @MainActor () -> Date,
        @ViewBuilder content: @escaping (Date) -> Content
    ) {
        self.moment = moment
        self.now = now
        self.content = content
    }

    public var body: some View {
        // The clock, and never less than the tick that this was made again for.
        content(max(tick, now()))
            .task(id: moment) { await keepTime() }
    }

    private func keepTime() async {
        while !Task.isCancelled {
            let time = now()
            tick = time
            await wait(TimedMoments.next(after: time, or: moment).timeIntervalSince(time))
        }
    }
}

/// When timed content is made again.
enum TimedMoments {
    /// The next full minute after a time, or a moment that comes before it.
    static func next(after time: Date, or moment: Date?) -> Date {
        let minutes = (time.timeIntervalSinceReferenceDate / 60).rounded(.down) + 1
        let minute = Date(timeIntervalSinceReferenceDate: minutes * 60)
        guard let moment, moment > time else { return minute }
        return min(moment, minute)
    }
}
