// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightExplain
import SightPresentation

/// Where a build asks for updates and the key it checks the answers with, as they were built into it.
///
/// Only a release has them (docs/engineering/updates.md §3.1). They are read from the app's own Info.plist and never
/// from the preferences, where any program of the person's could write another address.
struct UpdateSource: Sendable, Hashable {
    /// The address of the list of versions.
    let address: URL

    /// Reads them from what an app's Info.plist holds. `nil` unless there is an `https` address with a host and a key
    /// of the right length: a build with one of them alone, or with something else in its place, asks nobody.
    init?(info: [String: Any]) {
        guard let text = info["SUFeedURL"] as? String, let address = URL(string: text),
              address.scheme == "https", address.host()?.isEmpty == false, address.user() == nil,
              let key = info["SUPublicEDKey"] as? String, Data(base64Encoded: key)?.count == Self.keyLength
        else { return nil }
        self.address = address
    }

    /// How long an Ed25519 public key is, in bytes.
    private static let keyLength = 32
}

extension UpdateRelease {
    /// The release that an app is, from its Info.plist, or `nil` when its version or its build number can't be read.
    init?(info: [String: Any]) {
        self.init(version: info["CFBundleShortVersionString"] as? String, build: info["CFBundleVersion"] as? String)
    }
}

public extension UpdateSetup {
    /// What this copy of the app is, from its own Info.plist (`Bundle.main.infoDictionary`), and where it runs. `nil`
    /// when its version or its build number can't be read: such a copy has no updates.
    init?(launch: Launch, info: [String: Any], isInApplications: Bool) {
        guard let running = UpdateRelease(info: info) else { return nil }
        self.init(
            launch: launch, running: running, hasAddressAndKey: UpdateSource(info: info) != nil,
            isInApplications: isInApplications, macOS: UpdateMacOS(ProcessInfo.processInfo.operatingSystemVersion)
        )
    }

    /// The server that a copy of the app asks, from its own Info.plist, or `nil` for a copy that asks nobody.
    static func host(info: [String: Any]) -> String? {
        UpdateSource(info: info)?.address.host()
    }
}
