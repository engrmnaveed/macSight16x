// SPDX-License-Identifier: Apache-2.0

/// Who made a flow, as far as S1 needs to know: the programs of its test matrix, by where macOS and their installers
/// put them, and three catch-alls. A process's path is compared with the fixed prefixes below and never kept.
///
/// The prefixes are the standard install locations. Session 0 confirmed them on the test Mac for Safari, Firefox,
/// Chrome, mDNSResponder, curl and git; networkQuality's is still **Verify**. A program that is installed elsewhere is
/// counted as `other`. The rule for WebKit is not a location: see `webKit`.
enum PathBucket: String, ReportEnum {
    case safari
    /// WebKit's own processes, such as its networking process: any path that holds `/WebKit.framework/`.
    ///
    /// **Verify.** This is a hypothesis (ruling D2). In session 1, on macOS 27.2.1, the part-1 table's three WebKit
    /// prefixes matched nothing, and Safari's page flows fell to the `/System/` catch-all (`otherApple`). Wherever the
    /// framework now lives (a cryptex, a staged copy), a path inside it holds this text. The shape counts of each
    /// bucket (`PathShapes`) say what the paths that fall to the catch-all look like, so session 2 confirms or corrects
    /// this.
    case webKit
    case firefox
    case chrome
    case mDNSResponder
    /// `/usr/sbin/mDNSResponderHelper`, which session 0 saw beside mDNSResponder. Its own bucket, so that the
    /// resolver's counts (the `mDNSResponder` bucket's) do not include it, and its flows, if it makes any, are
    /// counted apart.
    case mDNSResponderHelper
    case curl
    case networkQuality
    case git
    /// Any other program in a place only macOS writes to.
    case otherApple
    case other
    /// The flow's process could not be read: it had gone, it was a new process by then, or reading it failed.
    case notIdentified
    /// The flow carried no audit token to read a process from.
    case noToken

    /// How a fixed path is matched.
    enum Match: Sendable {
        /// The path starts with the text, which ends with a slash.
        case folder
        /// The path is the text.
        case file
        /// The path holds the text anywhere.
        case contains
    }

    /// A fixed path and the bucket of the programs under it.
    struct FixedPath: Sendable {
        let text: String
        let match: Match
        let bucket: PathBucket

        init(_ text: String, _ match: Match, _ bucket: PathBucket) {
            self.text = text
            self.match = match
            self.bucket = bucket
        }

        /// Whether a path given as its bytes matches this entry.
        func matches(_ path: UnsafeBufferPointer<UInt8>) -> Bool {
            switch match {
            case .folder: path.starts(with: text.utf8)
            case .file: path.elementsEqual(text.utf8)
            case .contains: PathText.contains(text.utf8, in: path)
            }
        }
    }

    /// The fixed paths, most specific first. The first that matches wins.
    static let paths: [FixedPath] = [
        FixedPath("/Applications/Safari.app/", .folder, .safari),
        FixedPath("/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app/", .folder, .safari),
        FixedPath("/System/Cryptexes/App/System/Applications/Safari.app/", .folder, .safari),
        // Verify: a hypothesis, the one rule here that is not a place (see `webKit`).
        FixedPath("/WebKit.framework/", .contains, .webKit),
        FixedPath("/Applications/Firefox.app/", .folder, .firefox),
        FixedPath("/Applications/Google Chrome.app/", .folder, .chrome),
        FixedPath("/usr/sbin/mDNSResponder", .file, .mDNSResponder),
        FixedPath("/usr/sbin/mDNSResponderHelper", .file, .mDNSResponderHelper),
        FixedPath("/usr/bin/curl", .file, .curl),
        FixedPath("/usr/bin/networkQuality", .file, .networkQuality),
        FixedPath("/usr/bin/git", .file, .git),
        FixedPath("/Applications/Xcode.app/Contents/Developer/usr/bin/git", .file, .git),
        FixedPath("/Applications/Xcode.app/Contents/Developer/usr/libexec/git-core/", .folder, .git),
        FixedPath("/Library/Developer/CommandLineTools/usr/bin/git", .file, .git),
        FixedPath("/Library/Developer/CommandLineTools/usr/libexec/git-core/", .folder, .git),
        FixedPath("/System/", .folder, .otherApple),
        FixedPath("/usr/bin/", .folder, .otherApple),
        FixedPath("/usr/sbin/", .folder, .otherApple),
        FixedPath("/usr/libexec/", .folder, .otherApple),
        FixedPath("/usr/lib/", .folder, .otherApple),
        FixedPath("/bin/", .folder, .otherApple),
        FixedPath("/sbin/", .folder, .otherApple),
        FixedPath("/Library/Apple/", .folder, .otherApple),
    ]

    /// The bucket of an executable path given as its bytes. Anything that matches no fixed path is `other`.
    static func classify(_ path: UnsafeBufferPointer<UInt8>) -> PathBucket {
        for entry in paths where entry.matches(path) {
            return entry.bucket
        }
        return .other
    }

    /// The bucket's place in `allCases`, for the arrays a report keeps one count per bucket in.
    var index: Int {
        Self.allCases.firstIndex(of: self) ?? 0
    }
}
