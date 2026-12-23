// SPDX-License-Identifier: Apache-2.0

/// Which watch-list entry a file open was of. The entries have fixed places (`WatchList.entries`), which never change
/// once a report has used them; the last three cases are not entries but what the classifier says of a path that is
/// none of them.
enum WatchTarget: String, ReportEnum {
    /// The decoy folder of fixed, non-secret files that the lab tool opens.
    case decoys
    /// The usual places for keys in the test account's home.
    case keys
    /// The usual places for cloud logins in the test account's home.
    case cloudLogins
    /// Browser profiles in the test account's home.
    case safariProfile, chromeProfile, firefoxProfile
    /// A path that matched no entry. With target-path muting inverted to the list, there should be none.
    case notOnList
    /// A path that is not in plain form: not absolute, or holding an empty, `.` or `..` part, or a zero byte. Never
    /// matched against an entry, so that `..` cannot make a path outside the list look like one on it.
    case irregular
    /// Longer than `ObservedBytes.longest`, and not read.
    case tooLong

    static let ordered = allCases
}

/// Where a watch path starts.
enum WatchBase: Sendable, Equatable {
    /// The path is absolute and fixed.
    case fixed
    /// The path follows the test account's home folder.
    case home
}

/// How a watch path is matched.
enum WatchMatch: Sendable, Equatable {
    /// Everything under a folder: the text ends with a slash.
    case folder
    /// One file: the text is the whole path.
    case file
}

/// One path on the watch list.
struct WatchPath: Sendable {
    let target: WatchTarget
    let base: WatchBase
    let text: [UInt8]
    let match: WatchMatch

    init(_ target: WatchTarget, _ base: WatchBase, _ text: String, _ match: WatchMatch) {
        self.target = target
        self.base = base
        self.text = Array(text.utf8)
        self.match = match
    }
}

/// A mute target for the file client: the bytes of a path, and whether it is a folder (a prefix) or one file (a
/// literal). Made from fixed text and, for the home entries, the validated home folder; never from observed text.
struct MuteTarget: Sendable, Equatable {
    let bytes: [UInt8]
    let match: WatchMatch
}

/// The watch list: the decoy folder, and the usual places for keys, cloud logins and browser profiles in the test
/// account's home folder.
enum WatchList {
    /// The entries, in their fixed places.
    static let entries: [WatchTarget] = [.decoys, .keys, .cloudLogins, .safariProfile, .chromeProfile, .firefoxProfile]

    /// The paths: fixed, each a folder that public documentation names as the default place (read in December 2026, the
    /// source beside each), and none taken from any account. A place that a program was told to use instead is not
    /// watched. Neither are a browser's caches, which it keeps elsewhere, nor Safari's website data, which no source
    /// read names: the cost of a browser's profile is therefore a lower bound. `PlaceholderTests` holds the list.
    /// **Verify** on the test Mac: that the programs there use these places.
    static let paths: [WatchPath] = [
        WatchPath(.decoys, .fixed, "/Users/Shared/S6-decoys/", .folder),
        // ssh(1), "Files".
        WatchPath(.keys, .home, "/.ssh/", .folder),
        // The GnuPG manual (gnupg.org/documentation/manuals/gnupg/GPG-Configuration.html). The private keys are in a
        // folder inside it (Agent-Configuration.html, in the same manual).
        WatchPath(.keys, .home, "/.gnupg/", .folder),
        // The folder of the login keychain: Apple's TN3137, "On Mac keychain APIs and implementations".
        WatchPath(.keys, .home, "/Library/Keychains/", .folder),
        // AWS SDKs and Tools Reference Guide, "Finding and changing the location of the shared config and credentials
        // files" (docs.aws.amazon.com/sdkref/latest/guide/file-location.html).
        WatchPath(.cloudLogins, .home, "/.aws/", .folder),
        // Google Cloud's pages on gcloud CLI configurations (docs.cloud.google.com/sdk/docs/configurations) and on
        // Application Default Credentials
        // (docs.cloud.google.com/docs/authentication/application-default-credentials).
        WatchPath(.cloudLogins, .home, "/.config/gcloud/", .folder),
        // Microsoft Learn, "Azure CLI configuration options"
        // (learn.microsoft.com/en-us/cli/azure/azure-cli-configuration).
        WatchPath(.cloudLogins, .home, "/.azure/", .folder),
        // Kubernetes, "Organizing Cluster Access Using kubeconfig Files"
        // (kubernetes.io/docs/concepts/configuration/organize-cluster-access-kubeconfig/).
        WatchPath(.cloudLogins, .home, "/.kube/", .folder),
        // No page of Apple's that names Safari's folders was found. These three are the ones Chromium's importer of
        // Safari's data names in its public source (chrome/common/importer/safari_importer_utils.mm): the bookmarks and
        // the history, the tabs, and the cookies.
        WatchPath(.safariProfile, .home, "/Library/Safari/", .folder),
        WatchPath(.safariProfile, .home, "/Library/Containers/com.apple.Safari/Data/Library/Safari/", .folder),
        WatchPath(.safariProfile, .home, "/Library/Containers/com.apple.Safari/Data/Library/Cookies/", .folder),
        // Chromium's documentation, "User Data Directory" (docs/user_data_dir.md in its public source).
        WatchPath(.chromeProfile, .home, "/Library/Application Support/Google/Chrome/", .folder),
        // Firefox Source Docs, "Profiles Service" (source.firefox.dev/docs/toolkit/profile/).
        WatchPath(.firefoxProfile, .home, "/Library/Application Support/Firefox/Profiles/", .folder),
    ]

    /// The entry's fixed place, or `nil` for a case that is not an entry.
    static func place(of target: WatchTarget) -> Int? {
        entries.firstIndex(of: target)
    }

    /// The entry an opened path is of. A home entry is matched only when a validated home folder is given. `paths` is
    /// the watch list's own, except in tests.
    static func target(of path: Span<CChar>, home: HomeFolder?, paths: [WatchPath] = WatchList.paths) -> WatchTarget {
        if path.count > ObservedBytes.longest {
            return .tooLong
        }
        if !isPlain(path) {
            return .irregular
        }
        for entry in paths {
            let offset: Int
            switch entry.base {
            case .fixed:
                offset = 0
            case .home:
                guard let home, ObservedBytes.matches(path, at: 0, home.bytes) else {
                    continue
                }
                offset = home.bytes.count
            }
            let found = switch entry.match {
            case .folder: ObservedBytes.matches(path, at: offset, entry.text)
            case .file: ObservedBytes.ends(path, at: offset, with: entry.text)
            }
            if found {
                return entry.target
            }
        }
        return .notOnList
    }

    /// Whether a path is absolute and in plain form: no zero byte, and no part that is empty, `.` or `..`. A final
    /// slash is allowed.
    static func isPlain(_ path: Span<CChar>) -> Bool {
        guard !path.isEmpty, path[0] == 0x2F else {
            return false
        }
        var partLength = 0
        var dots = 0
        for index in 1 ..< path.count {
            let byte = path[index]
            if byte == 0 {
                return false
            }
            if byte == 0x2F {
                if partLength == 0 || partLength == dots && dots <= 2 {
                    return false
                }
                partLength = 0
                dots = 0
                continue
            }
            partLength += 1
            dots += byte == 0x2E ? 1 : 0
        }
        return !(partLength > 0 && partLength == dots && dots <= 2)
    }

    /// The file client's mute targets. The home entries are made only with a validated home folder, and only for the
    /// entries that have paths. `paths` is the watch list's own, except in tests.
    static func muteTargets(home: HomeFolder?, paths: [WatchPath] = WatchList.paths) -> [MuteTarget] {
        paths.compactMap { entry in
            switch entry.base {
            case .fixed:
                return MuteTarget(bytes: entry.text, match: entry.match)
            case .home:
                guard let home else {
                    return nil
                }
                return MuteTarget(bytes: home.bytes + entry.text, match: entry.match)
            }
        }
    }
}
