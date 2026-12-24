// SPDX-License-Identifier: Apache-2.0

/// One release of Sight: the version people read, and the build number that orders releases.
///
/// The build number is one whole number that rises with every release. The update library compares it and nothing else,
/// so nothing here compares the versions. A candidate and the release it was for say the same version.
public struct UpdateRelease: Sendable, Hashable {
    /// The version people read.
    public let version: UpdateVersion

    /// The build number, from 1 up.
    public let build: Int

    /// The build numbers accepted: up to nine digits.
    private static let builds = 1 ... 999_999_999

    /// The release named by two texts from the app's Info.plist or the list of versions, or `nil` when either is
    /// missing or of another shape. Both are untrusted. A build number is ASCII digits with no zero in front.
    public init?(version: String?, build: String?) {
        guard let version = version.flatMap(UpdateVersion.init), let build, build.first != "0",
              build.unicodeScalars.allSatisfy({ ("0" ... "9").contains($0) }),
              let number = Int(build), Self.builds.contains(number)
        else { return nil }
        self.version = version
        self.build = number
    }

    /// Whether this release came out after the other one, by the build number alone.
    public func isNewer(than other: Self) -> Bool {
        build > other.build
    }
}

extension UpdateRelease: Codable {
    private enum CodingKeys: String, CodingKey {
        case version
        case build
    }

    /// Reads a release that was kept, and refuses a version or a build number of another shape.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decode(UpdateVersion.self, forKey: .version)
        build = try container.decode(Int.self, forKey: .build)
        guard Self.builds.contains(build) else {
            throw DecodingError.dataCorruptedError(
                forKey: .build, in: container, debugDescription: "not a build number"
            )
        }
    }
}
