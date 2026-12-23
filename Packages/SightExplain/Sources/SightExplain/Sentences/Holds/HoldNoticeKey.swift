// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The words of `HoldNotice` (`WordsKey` says how they are looked up). All are proposals, listed in
/// `docs/engineering/views.md` §12.11.
enum HoldNoticeKey: WordsKey {
    /// "It had already stopped by itself. Nothing was allowed."
    case alreadyStopped
    /// "It had already gone through by itself."
    case alreadyWentThrough
    /// "Sight couldn't make that change, so it's still held. You can allow it once or keep it stopped."
    case changeRefused
    /// "Sight couldn't make that change, so it's still held. You can keep it stopped."
    case changeRefusedNothingWaits

    func resource(_: String, _: String, _: String, _: String) -> LocalizedStringResource {
        switch self {
        case .alreadyStopped:
            LocalizedStringResource(
                "It had already stopped by itself. Nothing was allowed.",
                comment: "On the hold prompt, when the person allowed a connection after its time was up."
            )
        case .alreadyWentThrough:
            LocalizedStringResource(
                "It had already gone through by itself.",
                comment: "On the hold prompt, when the person answered after the connection's time was up."
            )
        case .changeRefused:
            LocalizedStringResource(
                "Sight couldn't make that change, so it's still held. You can allow it once or keep it stopped.",
                comment: "On the hold prompt, when a lasting answer could not be saved."
            )
        case .changeRefusedNothingWaits:
            LocalizedStringResource(
                "Sight couldn't make that change, so it's still held. You can keep it stopped.",
                comment: "On the hold prompt, when a lasting answer could not be saved and nothing is left to allow."
            )
        }
    }
}
