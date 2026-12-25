// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Every sentence about updates (M6-02), wherever it stands: the first run, Settings (E1, E5), the menus, Glance, the
/// update window and the help page. A sentence is written here once and nowhere else.
///
/// Except for the words the copy guide has (§10, E1), all of them are proposals, listed in `docs/engineering/views.md`
/// §19. None of them says that a check or an update is safe, or that Sight's own activity always shows the check.
public enum UpdateText {
    // MARK: - What a check sends

    /// The switch, in the first run and in Settings (copy guide §10, E1).
    public static let checkAutomatically = String(
        localized: "Check for updates automatically",
        comment: "Switch in the first run and in Settings: the app asks once a day whether there is a newer version."
    )

    /// The sentence under that switch, and on the help page. Whoever changes what a check sends changes it here.
    ///
    /// It is true only of a check that sends one fixed language, takes no cookies, keeps no answer whose mark it would
    /// send back, and names the app and its version and nothing of the system. The sentence is about what Sight puts
    /// into the request: "says", and not "sends", since a server learns more from the connection
    /// (`whatElseTheServerSees`).
    public static let whatACheckSends = String(
        localized: """
        Once a day. A check says which version of \(SightProduct.shortName) you have, and nothing else about this Mac. \
        \(serverSeesAddress)
        """,
        comment: """
        Under the switch for automatic update checks. The first argument is the product's short name, the second the \
        sentence about the internet address.
        """
    )

    /// On the help page alone, right after `whatACheckSends`: what the connection tells any server.
    public static let whatElseTheServerSees = String(
        localized: "It also sees when a check came, and can tell roughly which version of macOS you have.",
        comment: "Help page, after the text about the update check. \"It\" is the server that is asked."
    )

    /// The name of the item about updates under "What leaves this Mac" (copy guide §10, E5).
    public static let updateChecks = String(
        localized: "App update checks",
        comment: "Settings, under \"What leaves this Mac\": the name of the item about update checks (E5)."
    )

    /// The text of that item, or `nil` when `host` is not a host's name.
    ///
    /// The host is the one the app was built with, read from its Info.plist: a file anyone can edit in a copy of their
    /// own. So it is named only when it is a name of lower-case ASCII letters, digits and hyphens with a point in it.
    public static func whatLeaves(host: String) -> String? {
        guard isHostName(host) else { return nil }
        return String(
            localized: "\(SightProduct.shortName)'s version, to \(host). \(serverSeesAddress)",
            comment: """
            Settings, under "What leaves this Mac", after "App update checks". The arguments are the product's short \
            name, the host that is asked, and the sentence about the internet address.
            """
        )
    }

    private static let serverSeesAddress = String(
        localized: "The server also sees your internet address, as any server does.",
        comment: "The end of the two texts that say what an update check sends."
    )

    /// Whether a text is a host's name, and nothing else that would be read as a part of a sentence.
    static func isHostName(_ text: String) -> Bool {
        let labels = text.unicodeScalars.split(separator: ".", omittingEmptySubsequences: false)
        return text.utf8.count <= 253 && labels.count > 1 && labels.allSatisfy { label in
            (1 ... 63).contains(label.count) && label.first != "-" && label.last != "-"
                && label.allSatisfy { ("a" ... "z").contains($0) || ("0" ... "9").contains($0) || $0 == "-" }
        }
    }

    // MARK: - Versions

    /// The version that runs, as the name of its row in Settings (E1).
    public static func versionTitle(_ release: UpdateRelease) -> String {
        String(
            localized: "Version \(release.version.text)",
            comment: "Settings: name of the row with what is known of updates. The argument is the running version."
        )
    }

    /// The version that runs, as a sentence.
    public static func version(_ release: UpdateRelease) -> String {
        String(
            localized: "Version \(release.version.text).",
            comment: "Update window, before when it last checked. The argument is the version that runs."
        )
    }

    /// That a newer version is out, in Settings, Glance and the window.
    public static func isAvailable(_ release: UpdateRelease, over running: UpdateRelease) -> String {
        String(
            localized: "Version \(name(release, beside: running)) is available.",
            comment: "A newer version of the app is out. The argument is that version."
        )
    }

    /// The version that runs, under the one that is available.
    public static func youHave(_ running: UpdateRelease, beside release: UpdateRelease) -> String {
        String(
            localized: "You have version \(name(running, beside: release)).",
            comment: "Update window, under the newer version. The argument is the version that runs."
        )
    }

    /// The menus' line while a newer version is known.
    public static func updateTo(_ release: UpdateRelease, from running: UpdateRelease) -> String {
        String(
            localized: "Update to version \(name(release, beside: running))…",
            comment: "Menu item that opens the update window. The argument is the newer version."
        )
    }

    /// The menus' line while no newer version is known.
    public static let checkForUpdates = String(
        localized: "Check for updates…",
        comment: "Menu item that opens the update window, which then asks for a newer version."
    )

    /// The version, with the build number after it where the other release says the same version, as the About panel
    /// writes both. Only a person who ran a candidate meets that.
    static func name(_ release: UpdateRelease, beside other: UpdateRelease) -> String {
        release.version == other.version ? "\(release.version.text) (\(release.build))" : release.version.text
    }

    // MARK: - The last check

    /// No newer version was out at the last check, which was not long ago.
    public static let upToDate = String(
        localized: "Up to date.",
        comment: "Settings, after the version: the last check found nothing newer (E1)."
    )

    /// When the list of versions last answered.
    public static func lastChecked(_ date: Date, now: Date, formatter: SightFormatter) -> String {
        let day = formatter.day(date, now: now, context: .middleOfSentence)
        return String(
            localized: "Last checked \(day) at \(formatter.clockTime(date)).",
            comment: "Settings and the update window. The arguments are a day (\"today\", \"Mar 1\") and a time (E1)."
        )
    }

    /// No check has had an answer yet.
    public static let notChecked = String(
        localized: "Not checked yet.",
        comment: "Settings, after the version: no update check has had an answer so far."
    )

    /// A check is under way, in the row in Settings.
    public static let checking = String(
        localized: "Checking…",
        comment: "Settings, after the version, while the app asks for a newer version."
    )

    // MARK: - Limits and faults

    /// Why this copy cannot be updated from inside.
    public static func limit(_ limit: UpdateLimit) -> String {
        switch limit {
        case .builtFromSource:
            String(
                localized: "This copy was built from source. It doesn't check for updates.",
                comment: "Settings: this copy of the app was not made as a release, so it asks for no updates."
            )
        case .notInApplications:
            String(
                localized: "Move \(SightProduct.shortName) to Applications first.",
                comment: """
                The app runs from its disk image, where it cannot be updated or opened at login. The argument is the \
                product's short name.
                """
            )
        }
    }

    /// What went wrong, in one line. `release` is the version that was being fetched, where one was.
    public static func fault(_ fault: UpdateFault, release: UpdateRelease?, running: UpdateRelease) -> String {
        switch fault {
        case .noAnswer:
            return String(localized: "Couldn't check.", comment: "The check for a newer version had no answer.")
        case .listNotSigned:
            return String(
                localized: """
                The list of versions didn't carry \(SightProduct.shortName)'s signature, so it wasn't used.
                """,
                comment: "The answer to an update check was not signed by us. The argument is the product's short name."
            )
        case .downloadFailed:
            guard let release else {
                return String(
                    localized: "Couldn't download the new version.",
                    comment: "The newer version could not be fetched, and its number is not known."
                )
            }
            return String(
                localized: "Couldn't download version \(name(release, beside: running)).",
                comment: "The newer version could not be fetched. The argument is that version."
            )
        case .downloadNotSigned:
            return String(
                localized: "The download didn't carry \(SightProduct.shortName)'s signature, so it wasn't installed.",
                comment: "The downloaded version was not signed by us. The argument is the product's short name."
            )
        case .installFailed:
            guard let release else {
                return String(
                    localized: "Couldn't install the new version.",
                    comment: "The newer version could not be installed, and its number is not known."
                )
            }
            return String(
                localized: "Couldn't install version \(name(release, beside: running)).",
                comment: "The newer version could not be installed. The argument is that version."
            )
        case .accountMayNotReplace:
            return String(
                localized: """
                This account can't replace \(SightProduct.shortName). An administrator can install the new version.
                """,
                comment: "The person's account may not change the app. The argument is the product's short name."
            )
        }
    }

    // MARK: - The update window

    /// The window's title.
    public static let windowTitle = String(
        localized: "Update \(SightProduct.name)",
        comment: "Title of the update window. The argument is the product name."
    )

    /// The window while it waits for the answer.
    public static let checkingForNewer = String(
        localized: "Checking for a newer version…",
        comment: "Update window, while the app asks for a newer version."
    )

    /// The window when the list of versions named nothing newer. Whoever runs the address can hold an update back, so
    /// this says what was found and not what is out.
    public static let noNewerFound = String(
        localized: "No newer version was found.",
        comment: "Update window: the check that was just made found no newer version."
    )

    /// Above the notes of the new version.
    public static let whatChanged = String(
        localized: "What changed",
        comment: "Update window, the heading above the list of changes in the newer version."
    )

    /// What VoiceOver calls that list. It reads the lines under this name, so none of them sounds like a sentence of
    /// the app's own.
    public static let releaseNotes = String(
        localized: "Release notes",
        comment: "Update window, for VoiceOver: the name of the list of changes. The changes themselves are its value."
    )

    /// What pressing "Update and reopen" does.
    public static let whatHappens = String(
        localized: "\(SightProduct.shortName) downloads it, then closes and opens again.",
        comment: "Update window, above the buttons: what updating does. The argument is the product's short name."
    )

    /// The window while the new version is fetched.
    public static func downloading(_ release: UpdateRelease, over running: UpdateRelease) -> String {
        String(
            localized: "Downloading version \(name(release, beside: running)).",
            comment: "Update window, while the newer version is fetched. The argument is that version."
        )
    }

    /// How much of the new version is here. Both amounts come from the number formatter.
    public static func amount(_ received: String, of expected: String) -> String {
        String(
            localized: "\(received) of \(expected)",
            comment: "Update window, under \"Downloading\": the amount fetched and the whole, as \"4.2 MB of 12 MB\"."
        )
    }

    /// The window while the new version is unpacked.
    public static func unpacking(_ release: UpdateRelease, over running: UpdateRelease) -> String {
        String(
            localized: "Unpacking version \(name(release, beside: running)).",
            comment: "Update window, after the download. The argument is the newer version."
        )
    }

    /// The window in the moment before Sight closes.
    public static func installing(_ release: UpdateRelease, over running: UpdateRelease) -> String {
        String(
            localized: """
            Installing version \(name(release, beside: running)). \
            \(SightProduct.shortName) closes and opens again.
            """,
            comment: """
            Update window, the last thing it says. The arguments are the newer version and the product's short name.
            """
        )
    }
}
