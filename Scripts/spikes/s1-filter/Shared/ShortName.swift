// SPDX-License-Identifier: Apache-2.0

/// The class of a process's short name: one of the few programs session 1's scenarios ran, or another (ruling G2).
///
/// The short name is `pbi_comm`, which the background reader's first start read of a process (`proc_pidinfo` with
/// `PROC_PIDTBSDINFO`) returns with the start: the first bytes of the name of the file the process runs. It is compared
/// with the fixed text below where that read is made, and forgotten there: only the class leaves, and it is only
/// counted. It sorts the processes the flow-time cache did not know, so that the report can say, per class, how many
/// the reader identified and how many had gone before it could read them. A process gone by that read has no class.
///
/// The name is observed data, and any program can carry any name, so a class says what a process calls itself, not
/// what it is. It never gives a bucket: the bucket comes from the path alone.
enum ShortName: String, ReportEnum {
    case curl
    case dscacheutil
    case networkQuality
    /// `git`, and `git-remote-http` and `git-remote-https`, the helpers git runs to fetch over HTTP and HTTPS, which
    /// make the git scenario's connections. The published kernel source copies 16 bytes into `pbi_comm` and sets the
    /// last to zero, so `git-remote-https` comes back as `git-remote-http` and its own line can never match; it is
    /// kept in case macOS 27 differs (**Verify**).
    case git
    /// A name that is none of the above.
    case other
    /// No start read gave a name: the entry was not read, or the read failed.
    case notRead

    /// The class of a short name given as its bytes: those before the first zero byte, or all of them when there is
    /// none. Compares in place, with fixed text only; allocates nothing.
    static func of(_ bytes: UnsafeRawBufferPointer) -> ShortName {
        let length = bytes.firstIndex(of: 0) ?? bytes.count
        let name = UnsafeRawBufferPointer(rebasing: bytes[0 ..< length])
        if name.elementsEqual("curl".utf8) {
            return .curl
        }
        if name.elementsEqual("dscacheutil".utf8) {
            return .dscacheutil
        }
        if name.elementsEqual("networkQuality".utf8) {
            return .networkQuality
        }
        if name.elementsEqual("git".utf8) || name.elementsEqual("git-remote-http".utf8)
            || name.elementsEqual("git-remote-https".utf8)
        {
            return .git
        }
        return .other
    }

    /// The class's place in `allCases`, for the counts a report keeps one record per class in.
    var index: Int {
        Self.allCases.firstIndex(of: self) ?? 0
    }
}
