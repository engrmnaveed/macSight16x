// SPDX-License-Identifier: Apache-2.0

/// Who made a flow, as far as S1 needs to know: the programs of its test matrix, by where macOS and their installers
/// put them, and three catch-alls. A process's path is compared with the fixed prefixes below and never kept.
///
/// The prefixes are the standard install locations. **Verify** them on the test Mac with `Scripts/probe` before the
/// first session (the runbook says how); a program that is installed elsewhere is counted as `other`.
enum PathBucket: String, ReportEnum {
    case safari
    /// WebKit's own processes, such as its networking process.
    case webKit
    case firefox
    case chrome
    case mDNSResponder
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
    }

    /// The fixed paths, most specific first. The first that matches wins.
    static let paths: [FixedPath] = [
        FixedPath("/Applications/Safari.app/", .folder, .safari),
        FixedPath("/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app/", .folder, .safari),
        FixedPath("/System/Cryptexes/App/System/Applications/Safari.app/", .folder, .safari),
        FixedPath("/System/Library/Frameworks/WebKit.framework/", .folder, .webKit),
        FixedPath("/System/Volumes/Preboot/Cryptexes/OS/System/Library/Frameworks/WebKit.framework/", .folder, .webKit),
        FixedPath("/System/Cryptexes/OS/System/Library/Frameworks/WebKit.framework/", .folder, .webKit),
        FixedPath("/Applications/Firefox.app/", .folder, .firefox),
        FixedPath("/Applications/Google Chrome.app/", .folder, .chrome),
        FixedPath("/usr/sbin/mDNSResponder", .file, .mDNSResponder),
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
        for entry in paths {
            let text = entry.text.utf8
            switch entry.match {
            case .folder where path.starts(with: text),
                 .file where path.elementsEqual(text):
                return entry.bucket
            default:
                continue
            }
        }
        return .other
    }

    /// The bucket's place in `allCases`, for the arrays a report keeps one count per bucket in.
    var index: Int {
        Self.allCases.firstIndex(of: self) ?? 0
    }
}
