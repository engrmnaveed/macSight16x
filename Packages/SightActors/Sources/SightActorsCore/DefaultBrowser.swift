// SPDX-License-Identifier: Apache-2.0

/// What macOS answers when it is asked for the person's default browser. There are three answers, so that nobody takes
/// something that cannot be placed for there being none.
public enum DefaultBrowser: Sendable, Hashable {
    /// macOS names no app.
    case notNamed

    /// This app. One that cannot be read, or that lies where Sight may not look, has its place and no signature.
    case app(InstalledApp)

    /// macOS names something that is not there, or that cannot be shown to be one app, itself or where a link leads,
    /// such as a folder that other apps lie in. Its place on the list of browsers would make each of them a browser.
    case notOneApp
}
