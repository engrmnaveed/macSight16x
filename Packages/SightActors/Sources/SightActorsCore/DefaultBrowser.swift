// SPDX-License-Identifier: Apache-2.0

import SightCore

/// What macOS answers when it is asked for the person's default browser. There are four answers, so that nobody takes
/// something that cannot be placed, or that is gone, for there being none.
public enum DefaultBrowser: Sendable, Hashable {
    /// macOS names no app.
    case notNamed

    /// This app. One that cannot be read, or that lies where Sight may not look, has its place and no signature.
    case app(InstalledApp)

    /// macOS names a path at which nothing is, not even a link, as of a browser that was deleted. The path is spelled
    /// as the kernel spells it, as far as there still is something. Untrusted.
    case gone(ObservedString)

    /// macOS names something that cannot be shown to be one app, itself or where a link leads, such as a folder that
    /// other apps lie in, or a link that leads to nothing. Its place on the list of browsers would make each of them a
    /// browser.
    case notOneApp
}
