// SPDX-License-Identifier: Apache-2.0

import Foundation

/// What the host knows about itself and the extension it carries, read from its own bundle and signature.
///
/// No identifier is written in the source: the host's comes from its bundle, the extension's from the one bundle in
/// `Contents/Library/SystemExtensions`, and it is used only if it is the host's own with `.filter` added. The Mach
/// service name holds the team, so it is used to connect and never shown, logged or saved.
struct HostFacts: Sendable {
    let productName: String
    let identifier: String?
    let build: BuildStamp?
    /// The embedded extension's identifier, when it is the host's with `.filter` added.
    let extensionIdentifier: String?
    /// The service to connect to and the requirement the filter must meet, when this build can check its peer.
    let connection: Connection?
    /// Whether the system gives the host a container for the app group it shares with the filter, and whether its
    /// path holds the team's prefix (question 21, AG-3). `nil` when the signature has no team. The path is not kept.
    let groupContainer: GroupContainer?

    struct GroupContainer: Sendable {
        let available: Bool
        let hasTeamPrefix: Bool
    }

    struct Connection: Sendable {
        let serviceName: String
        let requirement: String
    }

    static func read() -> HostFacts {
        let bundle = Bundle.main
        let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? "Host"
        let identifier = bundle.bundleIdentifier
        let embedded = embeddedExtension(in: bundle)
        let extensionIdentifier = embedded?.bundleIdentifier.flatMap { found in
            identifier.map { $0 + PeerRequirement.filterSuffix } == found ? found : nil
        }
        let own = OwnSignature.read()
        var connection: Connection?
        if extensionIdentifier != nil,
           let requirement = PeerRequirement.text(forPeerOf: .host, ownTeam: own.team, ownIdentifier: own.identifier),
           let expected = PeerRequirement.serviceName(ownTeam: own.team, hostIdentifier: own.identifier),
           let info = embedded?.object(forInfoDictionaryKey: "NetworkExtension") as? [String: Any],
           let service = info["NEMachServiceName"] as? String, service == expected
        {
            connection = Connection(serviceName: service, requirement: requirement)
        }
        return HostFacts(
            productName: String(name.prefix(64)),
            identifier: identifier,
            build: BuildStamp.parse(bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String),
            extensionIdentifier: extensionIdentifier,
            connection: connection,
            groupContainer: groupContainer(own)
        )
    }

    /// The group is the team and the host's identifier, as the entitlements name it.
    private static func groupContainer(_ own: OwnSignature) -> GroupContainer? {
        guard let team = own.team, PeerRequirement.isTeam(team), let identifier = own.identifier,
              PeerRequirement.isIdentifier(identifier)
        else {
            return nil
        }
        let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: team + "." + identifier)
        return GroupContainer(
            available: url != nil,
            hasTeamPrefix: url?.path(percentEncoded: false).contains(team + ".") ?? false
        )
    }

    /// The one system extension bundle the app carries, or `nil` when there is not exactly one.
    private static func embeddedExtension(in bundle: Bundle) -> Bundle? {
        let folder = bundle.bundleURL.appending(path: "Contents/Library/SystemExtensions", directoryHint: .isDirectory)
        let found = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let extensions = found.filter { $0.pathExtension == "systemextension" }
        guard extensions.count == 1 else {
            return nil
        }
        return Bundle(url: extensions[0])
    }
}
