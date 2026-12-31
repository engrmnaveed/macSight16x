// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Proposals for the day pages. A cause is given only when the recorder knows it.
public enum RecordingNotice: Sendable, Hashable, CaseIterable {
    case opening, anotherCopy, copyUnknown, notOpened, newer, damage, diskFull
    case lists, held, heldLong, writeFailed, clearing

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
        case .notOpened, .newer, .damage, .diskFull: LedgerNotice.notOpened.title.text
        case .lists, .held, .heldLong, .writeFailed: RecordingKey.paused.text()
        case .clearing: LedgerNotice.clearing.title.text
        }
    }

    public var detail: String? {
        switch self {
        case .opening: nil
        case .anotherCopy: OpeningKey.anotherCopy.text()
        case .copyUnknown: OpeningKey.copyUnknown.text()
        case .notOpened: LedgerNoticeKey.nothingRecorded.text()
        case .newer: reason(.newer)
        case .damage: reason(.damage)
        case .diskFull: reason(.diskFull)
        case .lists: RecordingKey.lists.text()
        case .held: RecordingKey.held.text()
        case .heldLong: RecordingKey.heldLong.text()
        case .writeFailed: RecordingKey.writeFailed.text()
        case .clearing: LedgerNotice.clearing.detail?.text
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
    /// "Sight is opening its record." Proposal.
    case opening
    /// "This copy of Sight isn't recording." Proposal.
    case copy
    /// "Another copy was already open, so this one only shows live vitals." Proposal.
    case anotherCopy
    /// "Sight couldn't tell whether another copy was open, so this one only shows live vitals." Proposal.
    case copyUnknown
    /// "A newer version of Sight saved this record." Proposal.
    case newer
    /// "The record may be damaged." Proposal.
    case damage
    /// "The disk needs more free space." Proposal.
    case diskFull

    func resource(_: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .opening:
            LocalizedStringResource(
                "Sight is opening its record.",
                comment: "Recording notice on the day pages."
            )
        case .copy:
            LocalizedStringResource(
                "This copy of Sight isn't recording.",
                comment: "Recording notice on the day pages."
            )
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
            LocalizedStringResource(
                "A newer version of Sight saved this record.",
                comment: "Recording notice on the day pages."
            )
        case .damage:
            LocalizedStringResource(
                "The record may be damaged.",
                comment: "Recording notice on the day pages."
            )
        case .diskFull:
            LocalizedStringResource(
                "The disk needs more free space.",
                comment: "Recording notice on the day pages."
            )
        }
    }
}

enum RecordingKey: WordsKey {
    /// "Sight isn't recording new connections." Proposal.
    case paused
    /// "It couldn't read the lists it needs to recognize agents and browsers." Proposal.
    case lists
    /// "It can't use the new list of browsers yet." Proposal.
    case held
    /// "It still can't use the new list of browsers. Recording may not resume on its own." Proposal.
    case heldLong
    /// "Sight keeps trying, but there may be gaps in the record." Proposal.
    case writeFailed
    /// "Sight saw too much activity to sum up here." Proposal.
    case tooMuchActivity

    func resource(_: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .paused:
            LocalizedStringResource(
                "Sight isn't recording new connections.",
                comment: "Recording notice on the day pages."
            )
        case .lists:
            LocalizedStringResource(
                "It couldn't read the lists it needs to recognize agents and browsers.",
                comment: "Recording notice on the day pages."
            )
        case .held:
            LocalizedStringResource(
                "It can't use the new list of browsers yet.",
                comment: "Recording notice on the day pages."
            )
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
            LocalizedStringResource(
                "Sight saw too much activity to sum up here.",
                comment: "Recording notice on the day pages."
            )
        }
    }
}
