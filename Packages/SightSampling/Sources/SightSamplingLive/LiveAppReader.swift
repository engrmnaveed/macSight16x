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
        return Self.read(at: place)
    }

    /// The person's default browser, from what macOS named as the app that opens web links, or `nil` where it named
    /// none.
    ///
    /// What macOS named is followed to where it is, through any link, since what runs there runs under that path. What
    /// is there is judged by one rule, since no place may hold other apps: it is the browser where it is called an app,
    /// or where it passes the strict check as one, which finds whatever lies beside an app's own contents. Anything
    /// else is not one app, as far as anyone can tell, and neither is something that is not there.
    public func defaultBrowser(named url: URL?) -> DefaultBrowser {
        defaultBrowser(named: url) { AppleAnchorCheck.app(at: $0) }
    }

    /// `reading` reads a folder that is not called an app. It is there for tests, whose apps no team has signed.
    func defaultBrowser(
        named url: URL?,
        reading: (URL) -> AppleAnchorCheck.AppOnDisk?
    ) -> DefaultBrowser {
        guard let url else { return .notNamed }
        let calledAnApp = app(at: url)
        if let calledAnApp {
            return .app(calledAnApp)
        }
        guard let place = Self.kernelPath(of: url), let found = reading(URL(filePath: place)), found.passedStrictCheck
        else { return .notOneApp }
        return .app(Self.app(found, at: place))
    }

    /// The app that is at a place now, where an app was found before: with that place, or with the one that a link
    /// leads to, as the kernel spells it. `nil` where nothing is, or where a link leads to something that is not called
    /// an app.
    ///
    /// The place itself need not be called one, as that of a default browser need not. Whatever is there is then given,
    /// also where it would no longer pass as a default browser: the place is on the list as it is, and this only says
    /// who signs there today.
    public func currentApp(at place: ObservedString) -> InstalledApp? {
        guard !place.isTruncated, let now = Self.kernelPath(of: URL(filePath: place.untrusted)),
              now == place.untrusted || Self.isCalledAnApp(now)
        else { return nil }
        return Self.read(at: now)
    }

    /// What is at a place in the kernel's spelling, also where it cannot be read.
    private static func read(at place: String) -> InstalledApp {
        AppleAnchorCheck.app(at: URL(filePath: place)).map { app($0, at: place) } ?? unread(at: place)
    }

    private static func isCalledAnApp(_ place: String) -> Bool {
        place.lowercased().hasSuffix(".app")
    }

    private static func app(_ found: AppleAnchorCheck.AppOnDisk, at place: String) -> InstalledApp {
        InstalledApp(
            place: ObservedString(place),
            name: ObservedString(name(from: found.properties) ?? folderName(of: place)),
            program: ObservedString(found.program.flatMap(kernelPath) ?? place),
            signing: found.signature.flatMap(identity)
        )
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
    ///
    /// `nil` where nothing is. A link that leads to nothing, or to where Sight cannot look, is left as it is when links
    /// are followed. No program runs under a link's own path, so that is nothing too.
    static func kernelPath(of url: URL) -> String? {
        let keys: Set<URLResourceKey> = [.canonicalPathKey, .isSymbolicLinkKey]
        guard let found = try? url.resolvingSymlinksInPath().resourceValues(forKeys: keys),
              found.isSymbolicLink == false
        else { return nil }
        return found.canonicalPath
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
