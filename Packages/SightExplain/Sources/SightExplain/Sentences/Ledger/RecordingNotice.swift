// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Day page notices from the copy guide. A cause is given only when the recorder knows it.
public enum RecordingNotice: Sendable, Hashable {
    case opening, anotherCopy, copyUnknown, notOpened, newer, damage
    case lists, held, heldLong, writeFailed, paused, deleting, clearing, clearingFailed
    case noRoom(needed: String?)

    public var keepsLists: Bool {
        self == .held || self == .heldLong || self == .writeFailed
    }

    public var keepsRuns: Bool {
        keepsLists || self == .clearing || self == .lists
    }

    public var title: String {
        switch self {
        case .opening: OpeningKey.opening.text()
        case .anotherCopy, .copyUnknown: OpeningKey.copy.text()
        case .notOpened, .newer, .damage: LedgerNotice.notOpened.title.text
        case .lists, .held, .heldLong, .writeFailed, .paused: RecordingKey.paused.text()
        case .clearing, .deleting, .clearingFailed, .noRoom: LedgerNotice.clearing.title.text
        }
    }

    public var detail: String? {
        switch self {
        case .opening, .paused: nil
        case .anotherCopy: OpeningKey.anotherCopy.text()
        case .copyUnknown: OpeningKey.copyUnknown.text()
        case .notOpened: LedgerNoticeKey.nothingRecorded.text()
        case .newer: reason(.newer)
        case .damage: reason(.damage)
        case .lists: RecordingKey.lists.text()
        case .held: RecordingKey.held.text()
        case .heldLong: RecordingKey.heldLong.text()
        case .writeFailed: RecordingKey.writeFailed.text()
        case .clearing, .deleting: LedgerNotice.clearing.detail?.text
        case .clearingFailed: LedgerNotice.clearingFailed.detail?.text
        case let .noRoom(needed): LedgerNotice.noRoom(needed: needed).detail?.text
        }
    }

    private func reason(_ why: OpeningKey) -> String {
        StatusKey.twoSentences.text(why.text(), LedgerNoticeKey.nothingRecorded.text())
    }

    public var line: String {
        detail.map { StatusKey.twoSentences.text(title, $0) } ?? title
    }

    public func omission(_ goingOn: SessionsGoingOn, _ formatter: SightFormatter) -> String? {
        guard case .known = goingOn.sessions else { return AgentsNotice.cannotTell.heading.text }
        return AgentsNotice.Count(goingOn.notStored, formatter: formatter).map {
            AgentsNotice.notListed($0).heading.text
        }
    }

    public func underRows(_ goingOn: SessionsGoingOn, _ formatter: SightFormatter) -> String {
        omission(goingOn, formatter).map { StatusKey.twoSentences.text(line, $0) } ?? line
    }
}

enum OpeningKey: WordsKey {
    /// "Sight is opening its record." (copy guide §5).
    case opening
    /// "This copy of Sight isn't recording." (copy guide §5).
    case copy
    /// "Another copy was already open, so this one only shows live vitals." (copy guide §5).
    case anotherCopy
    /// "Sight couldn't tell whether another copy was open, so this one only shows live vitals." (copy guide §5).
    case copyUnknown
    /// "A newer version of Sight saved this record." (copy guide §5).
    case newer
    /// "The record may be damaged." (copy guide §5).
    case damage

    func resource(_: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .opening:
            LocalizedStringResource("Sight is opening its record.", comment: "Day page notice.")
        case .copy:
            LocalizedStringResource("This copy of Sight isn't recording.", comment: "Day page notice.")
        case .anotherCopy:
            LocalizedStringResource(
                "Another copy was already open, so this one only shows live vitals.",
                comment: "Recording notice on the day pages."
            )
        case .copyUnknown:
            LocalizedStringResource(
                "Sight couldn't tell whether another copy was open, so this one only shows live vitals.",
                comment: "Recording notice on the day pages."
            )
        case .newer:
            LocalizedStringResource("A newer version of Sight saved this record.", comment: "Day page notice.")
        case .damage:
            LocalizedStringResource("The record may be damaged.", comment: "Day page notice.")
        }
    }
}

enum RecordingKey: WordsKey {
    /// "Sight isn't recording new connections." (copy guide §5).
    case paused
    /// "It couldn't read the lists it needs to recognize agents and browsers." (copy guide §5).
    case lists
    /// "It can't use the new list of browsers yet." (copy guide §5).
    case held
    /// "It still can't use the new list of browsers. Recording may not resume on its own." (copy guide §5).
    case heldLong
    /// "Sight keeps trying, but there may be gaps in the record." (copy guide §5).
    case writeFailed
    /// "Sight saw too much activity to sum up here." (copy guide §5).
    case tooMuchActivity

    func resource(_: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .paused:
            LocalizedStringResource("Sight isn't recording new connections.", comment: "Day page notice.")
        case .lists:
            LocalizedStringResource(
                "It couldn't read the lists it needs to recognize agents and browsers.",
                comment: "Recording notice on the day pages."
            )
        case .held:
            LocalizedStringResource("It can't use the new list of browsers yet.", comment: "Day page notice.")
        case .heldLong:
            LocalizedStringResource(
                "It still can't use the new list of browsers. Recording may not resume on its own.",
                comment: "Recording notice on the day pages."
            )
        case .writeFailed:
            LocalizedStringResource(
                "Sight keeps trying, but there may be gaps in the record.",
                comment: "Recording notice on the day pages."
            )
        case .tooMuchActivity:
            LocalizedStringResource("Sight saw too much activity to sum up here.", comment: "Day page notice.")
        }
    }
}
