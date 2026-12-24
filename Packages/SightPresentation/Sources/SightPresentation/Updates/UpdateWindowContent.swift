// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightExplain

/// What the update window shows, in words. Its title is `UpdateText.windowTitle` whatever it shows.
public struct UpdateWindowContent: Sendable, Hashable {
    /// How far something is.
    public enum Progress: Sendable, Hashable {
        /// Something is under way, and how much of it is left is not known.
        case unknown
        /// A share of the whole, from 0 to 1.
        case share(Double)
    }

    /// The sentence at the top.
    public let headline: String

    /// The line under it.
    public var detail: String?

    /// What changed in the version that is offered, under `UpdateText.whatChanged`. An offer with no notes has none.
    public var notes: UpdateNotes?

    /// What the first button does, above the buttons.
    public var explanation: String?

    /// How far a check, a download or an installation is.
    public var progress: Progress?

    /// The buttons, the main one first. Closing the window by other means is the same as the last one, except while
    /// there is no button: then it only closes the window.
    public let actions: [UpdateAction]

    /// Whether Return presses the main button yet. An offer's waits until the offer can have been read.
    public var isArmed = true
}

public extension UpdateModel {
    /// How long an offer is before the person until "Update and reopen" is taken: half a second. A Return pressed twice
    /// on "Try again" would else begin an update that nobody has read about.
    static let armsAfter: TimeInterval = 0.5

    /// Whether "Update and reopen" is taken at a moment. "Not now", and closing the window, always are.
    func isArmed(at now: Date) -> Bool {
        guard case .offered = session, window == .live, let offerShownAt else { return false }
        let shown = now.timeIntervalSince(offerShownAt)
        // A clock that was set back doesn't say how long it was, and a button that is dead for hours helps nobody.
        return shown < 0 || shown >= Self.armsAfter
    }

    /// Whether the window has an offer that nobody said was drawn yet (`AppUpdates.showedOffer()`).
    var isOfferNew: Bool {
        guard case .offered = session, window == .live else { return false }
        return offerShownAt == nil
    }

    /// When the page has to be made again although the model stands still: as "Update and reopen" begins to be taken.
    /// There is no such moment without an offer that was drawn.
    var armsAt: Date? {
        guard case .offered = session, window == .live else { return nil }
        return offerShownAt?.addingTimeInterval(Self.armsAfter)
    }

    /// What the update window shows, or `nil` while it is closed.
    func windowContent(now: Date, formatter: SightFormatter) -> UpdateWindowContent? {
        switch window {
        case nil:
            nil
        case .live:
            liveContent(now: now, formatter: formatter)
        case .answered:
            answeredContent(now: now, formatter: formatter)
        case let .fault(fault, release):
            faultContent(fault, release: release, now: now, formatter: formatter)
        }
    }

    /// Whether a check is under way, or waits to be asked.
    internal var isChecking: Bool {
        session == .checking || (session == .ending && isWaiting)
    }

    private func liveContent(now: Date, formatter: SightFormatter) -> UpdateWindowContent {
        switch session {
        case .none, .checking, .ending:
            UpdateWindowContent(headline: UpdateText.checkingForNewer, progress: .unknown, actions: [.cancel])
        case let .offered(offer):
            UpdateWindowContent(
                headline: UpdateText.isAvailable(offer.release, over: setup.running),
                detail: UpdateText.youHave(setup.running, beside: offer.release),
                notes: offer.notes.lines.isEmpty ? nil : offer.notes,
                explanation: UpdateText.whatHappens,
                actions: [.updateAndReopen, .notNow],
                isArmed: isArmed(at: now)
            )
        case let .working(release, .downloading(received, expected)):
            UpdateWindowContent(
                headline: UpdateText.downloading(release, over: setup.running),
                detail: Self.amount(received, of: expected, formatter: formatter),
                progress: Self.share(received, of: expected).map { .share($0) } ?? .unknown,
                actions: [.cancel]
            )
        case let .working(release, .unpacking):
            UpdateWindowContent(
                headline: UpdateText.unpacking(release, over: setup.running), progress: .unknown, actions: []
            )
        case let .working(release, .installing):
            UpdateWindowContent(
                headline: UpdateText.installing(release, over: setup.running), progress: .unknown, actions: []
            )
        }
    }

    private func answeredContent(now: Date, formatter: SightFormatter) -> UpdateWindowContent {
        if let newer {
            return UpdateWindowContent(
                headline: UpdateText.isAvailable(newer, over: setup.running),
                detail: UpdateText.youHave(setup.running, beside: newer),
                actions: [.update, .close]
            )
        }
        let version = UpdateText.version(setup.running)
        guard let answer else {
            return UpdateWindowContent(headline: UpdateText.notChecked, detail: version, actions: [.close])
        }
        let last = UpdateText.lastChecked(answer.date, now: now, formatter: formatter)
        guard stillHolds(answer, now: now) else {
            return UpdateWindowContent(headline: last, detail: version, actions: [.close])
        }
        let beyond = outOfReach(in: answer)
        return UpdateWindowContent(
            headline: beyond.map(words(for:)) ?? UpdateText.noNewerFound, detail: "\(version) \(last)",
            // Nobody knows why it was not offered, so the person may try by hand. The other reasons hold there too.
            actions: beyond?.obstacle == .notSaid ? [.openDownloadPage, .close] : [.close]
        )
    }

    private func faultContent(
        _ fault: UpdateFault, release: UpdateRelease?, now: Date, formatter: SightFormatter
    ) -> UpdateWindowContent {
        let actions: [UpdateAction]
        var last: String?
        switch fault {
        case .noAnswer, .listNotSigned:
            actions = [.tryAgain, .close]
            last = whatIsKnown(now: now, formatter: formatter)
        case .downloadFailed, .downloadNotSigned:
            actions = [.tryAgain, .close]
        case .installFailed:
            actions = [.tryAgain, .openDownloadPage, .close]
        case .accountMayNotReplace:
            actions = [.openDownloadPage, .close]
        }
        return UpdateWindowContent(
            headline: UpdateText.fault(fault, release: release, running: setup.running), detail: last, actions: actions
        )
    }

    /// What stays true when a check failed: the newer version that an earlier one found, also one that this copy can't
    /// take, as the row in Settings goes on saying, and when the last answer came. `nil` before any answer.
    private func whatIsKnown(now: Date, formatter: SightFormatter) -> String? {
        guard let answer else { return nil }
        let known = newer.map { UpdateText.isAvailable($0, over: setup.running) } ?? stillOutOfReach(now: now)
        let last = UpdateText.lastChecked(answer.date, now: now, formatter: formatter)
        return [known, last].compactMap(\.self).joined(separator: " ")
    }

    // MARK: - Amounts

    /// The share that is here. Both numbers come from the network: a whole that is not above zero, or less than what is
    /// here already, is no whole.
    private static func share(_ received: Int64, of expected: Int64?) -> Double? {
        guard let expected, expected > 0, (0 ... expected).contains(received) else { return nil }
        return Double(received) / Double(expected)
    }

    private static func amount(_ received: Int64, of expected: Int64?, formatter: SightFormatter) -> String? {
        guard received > 0 else { return nil }
        let here = formatter.byteSize(received)
        guard let expected, share(received, of: expected) != nil else { return here }
        return UpdateText.amount(here, of: formatter.byteSize(expected))
    }
}
