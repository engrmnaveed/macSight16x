// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The words of the row in Settings, Advanced, that uninstalls Sight (E6, M6-03).
///
/// The words of uninstalling are proposals for the copy guide (§5 and §10) but for the row's title and its button,
/// which are E6's. They name neither a system extension nor a helper, since 1.0 has neither, and none says that moving
/// the app to the Trash does the same.
public enum UninstallText {
    public static let heading = String(localized: "Uninstall", comment: "Heading above the only row in Advanced.")

    /// The row's title (E6).
    public static let rowTitle = String(
        localized: "Remove \(SightProduct.name) from this Mac",
        comment: "Settings, Advanced: title of the row that uninstalls the app. The argument is the product name."
    )

    /// What the row does.
    public static let rowCaption = String(
        localized: """
        Removes the app and its settings, and stops it opening at login. You choose whether what Sight recorded for \
        this account is deleted too.
        """,
        comment: "Settings, Advanced: caption of the row that uninstalls the app."
    )

    /// The row's button, which asks the question (E6).
    public static let rowButton = String(
        localized: "Uninstall \(SightProduct.name)…",
        comment: "Settings, Advanced: button that asks whether to uninstall. The argument is the product name."
    )
}
