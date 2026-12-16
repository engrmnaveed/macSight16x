// SPDX-License-Identifier: Apache-2.0

#if SWIFT_PACKAGE
    @testable import S6Shared
#endif

/// The values only a build for the test Mac carries, fixed when it is built and never read at run time (P2-2): the
/// client reads neither its bundle, its property list nor its own signature.
///
/// In the repository every value is empty, so a build made from the repository alone takes nothing to be ours and
/// writes no report. The spike's build script, for a signed build, compiles a file it makes in its place, of the same
/// shape, from the repository's prefix constant and the local signing settings; that file never enters the
/// repository. `BuildValuesTests` holds this one to empty.
enum BuildValues {
    /// The host app's bundle identifier, the lab tool's signing identifier and our team.
    static let ownIdentity: OwnIdentity? = nil
    /// The client's own bundle identifier, which names the report's folder (`ReportLocation`).
    static let clientIdentifier: [UInt8]? = nil
    /// The build's UTC date and time, `yyyymmddHHMMSS`.
    static let buildStamp: UInt64 = 0
}

/// Where the report is written: a folder named for the client in `/Library/Application Support/`, and in it the
/// report and its temporary sibling (`ReportFile`). Made from fixed text and the build's identifier, never from
/// anything observed. Whether the client may write there is to be confirmed on the test Mac (**Verify**).
enum ReportLocation {
    static let parent = Array("/Library/Application Support/".utf8)

    /// The folder, or `nil` without an identifier, or with one that is not of the form an identifier of ours takes:
    /// 1 to 255 ASCII letters, digits, dots and hyphens, starting with a letter.
    static func folder(clientIdentifier: [UInt8]?) -> [UInt8]? {
        guard let identifier = clientIdentifier, (1 ... 255).contains(identifier.count),
              let first = identifier.first, ObservedBytes.isLetter(first),
              identifier
                  .allSatisfy({ ObservedBytes.isLetter($0) || ObservedBytes.isDigit($0) || $0 == 0x2E || $0 == 0x2D })
        else {
            return nil
        }
        return parent + identifier
    }

    static func report(in folder: [UInt8]) -> [UInt8] {
        folder + [0x2F] + Array(ReportFile.name.utf8)
    }

    static func temporary(in folder: [UInt8]) -> [UInt8] {
        folder + [0x2F] + Array(ReportFile.temporaryName.utf8)
    }
}
