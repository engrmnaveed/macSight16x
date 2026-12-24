// SPDX-License-Identifier: Apache-2.0

import SightExplain

/// A newer release that was out when the list of versions was asked, and that the copy which asked could not install.
///
/// It is kept between runs, and by the next one the person may have updated macOS, or Sight. So it also says who asked,
/// and what stood in the way then is compared with what runs now each time it is shown.
public struct UpdateOutOfReach: Sendable, Hashable, Codable {
    /// The newer release.
    public let release: UpdateRelease

    /// What stood in the way.
    public let obstacle: UpdateObstacle

    /// The release that ran when the list was asked.
    public let running: UpdateRelease

    /// The macOS it ran on.
    public let macOS: UpdateMacOS

    /// Notes what stood in the way of a release, and who asked.
    public init(_ release: UpdateRelease, _ obstacle: UpdateObstacle, running: UpdateRelease, on macOS: UpdateMacOS) {
        self.release = release
        self.obstacle = obstacle
        self.running = running
        self.macOS = macOS
    }

    /// Whether it stands in the way of this release on this macOS too. Without a version of macOS to compare, it is
    /// taken to hold only where nothing changed since.
    func stands(before current: UpdateRelease, on mac: UpdateMacOS) -> Bool {
        switch obstacle {
        case let .needsNewerMacOS(from: first?): mac.isOlder(than: first)
        case let .needsOlderMacOS(upTo: last?): last.isOlder(than: mac)
        case .needsNewerMacOS(from: nil), .needsOlderMacOS(upTo: nil): mac == macOS
        case .needsAppleSilicon: true
        case .notSaid: mac == macOS && current == running
        }
    }
}
