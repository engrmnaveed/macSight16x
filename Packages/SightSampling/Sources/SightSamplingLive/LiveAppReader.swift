// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

/// Reads one app from the disk: where it is as the kernel spells it, what it calls itself, its own program and who
/// signed it (architecture §16.9). For the list of browsers, which asks about the few apps that may be on it; nothing
/// here looks for apps.
///
/// It is not behind a seam of the provider's and is not part of a look. The check reads every file that the app's
/// signature seals, so it can take a second for a large app and is not to be made on the main actor.
public struct LiveAppReader: Sendable {
    /// Makes a reader.
    public init() {}

    /// The app whose bundle is at `url`, or `nil` where there is none. A folder that is not called an app is none,
    /// however it is built: a place on the list of browsers stands for everything in it, so it may never be a folder
    /// that holds other apps.
    ///
    /// One that cannot be read as code is an app all the same, with a place and no signature: its program may be one
    /// that may be run and not read.
    public func app(at url: URL) -> InstalledApp? {
        guard let place = Self.kernelPath(of: url), Self.isCalledAnApp(place) else { return nil }
        guard let found = AppleAnchorCheck.app(at: URL(filePath: place)) else { return Self.unread(at: place) }
        let program = found.program.flatMap(Self.kernelPath)
        return InstalledApp(
            place: ObservedString(place),
            name: ObservedString(Self.name(from: found.properties) ?? Self.folderName(of: place)),
            program: ObservedString(program ?? place),
            signing: found.signature.flatMap(Self.identity)
        )
    }

    /// The app that macOS named by itself, such as the person's default browser. There always is an answer, so nobody
    /// can take it for macOS having named none: what `app(at:)` finds no app in is given where macOS says it is, with
    /// no signature. Not for an app that was looked for by what apps say of themselves.
    public func app(named url: URL) -> InstalledApp {
        app(at: url) ?? Self.unread(at: Self.kernelPath(of: url) ?? url.path(percentEncoded: false))
    }

    /// Where the app at a place is now, as the kernel spells it: the same place, or the one that a link leads to. `nil`
    /// where nothing is, or where a link leads to something that is not called an app.
    public func currentPlace(of place: ObservedString) -> ObservedString? {
        guard !place.isTruncated, let now = Self.kernelPath(of: URL(filePath: place.untrusted)),
              now == place.untrusted || Self.isCalledAnApp(now)
        else { return nil }
        return ObservedString(now)
    }

    private static func isCalledAnApp(_ place: String) -> Bool {
        place.lowercased().hasSuffix(".app")
    }

    /// An app of which nothing is known but its place.
    private static func unread(at place: String) -> InstalledApp {
        InstalledApp(
            place: ObservedString(place),
            name: ObservedString(folderName(of: place)),
            program: ObservedString(place),
            signing: nil
        )
    }

    /// A path as the kernel spells it: links followed, letter case as on the disk, and one spelling for a folder that
    /// can be reached by two. The path of a running program comes in this spelling, and the two are compared byte for
    /// byte.
    static func kernelPath(of url: URL) -> String? {
        try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.canonicalPathKey]).canonicalPath
    }

    /// What an app calls itself, or `nil` where it says nothing.
    private static func name(from properties: NSDictionary?) -> String? {
        ["CFBundleDisplayName", "CFBundleName"].lazy.compactMap { properties?[$0] as? String }.first { !$0.isEmpty }
    }

    private static func folderName(of place: String) -> String {
        URL(filePath: place).deletingPathExtension().lastPathComponent
    }

    /// The signature in the words of the model, or `nil` for one with no identifier, which says nothing.
    private static func identity(_ signature: AppleAnchorCheck.Signature) -> SigningIdentity? {
        signature.identifier.map { identifier in
            SigningIdentity(
                signingIdentifier: ObservedString(identifier),
                teamIdentifier: signature.teamIdentifier.map { ObservedString($0) },
                isPlatformBinary: signature.isPlatformBinary,
                isAdHoc: signature.isAdHoc,
                validity: LiveSignatureCalls.validity(signature.validity)
            )
        }
    }
}
