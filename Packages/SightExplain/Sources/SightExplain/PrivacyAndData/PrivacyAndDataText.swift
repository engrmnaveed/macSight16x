// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The titles of the parts of Settings, Privacy and data, and the lines that stand on their own there (M6-16).
///
/// They are proposals for the copy guide, except the footer, which E5 draws.
public enum PrivacyAndDataText {
    /// The title over the rows of times.
    public static let keeping = String(
        localized: "How long Sight keeps things",
        comment: "Settings, Privacy and data: title of the part that says how long each thing is kept."
    )

    /// Under the rows of times: when what is past its time goes.
    public static let keepingNote = String(
        localized: """
        Sight clears out what is past its time once a day, while it runs. If Sight is seldom open, things stay longer.
        """,
        comment: "Settings, Privacy and data: under the rows that say how long things are kept."
    )

    /// The title over "Delete everything".
    public static let yourData = String(
        localized: "Your data",
        comment: "Settings, Privacy and data: title of the part where the person deletes what was recorded."
    )

    /// The title over the row of browsers.
    public static let browsers = String(
        localized: "Browsers",
        comment: "Settings, Privacy and data: title of the part about the apps that are treated as browsers."
    )

    /// The title over what the app sends.
    public static let whatLeaves = String(
        localized: "What leaves this Mac",
        comment: "Settings, Privacy and data: title of the part that lists every request the app makes."
    )

    /// The last line of the page (E5).
    public static let footer = String(
        localized: "No accounts, no telemetry, no advertising.",
        comment: "Settings, Privacy and data: the last line of the page."
    )
}
