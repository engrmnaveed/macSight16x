// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

/// Reads one app from the disk: where it is as the kernel spells it, what it calls itself, its own program and who
/// signed it (architecture §16.9). For the list of browsers, which asks about the few apps that may be on it; nothing
/// here looks for apps.
///
/// Resolves the place off the caller's thread before asking who signed there. The check shares the time and
/// thread limits of checks of running programs, even across successive lists.
public struct LiveAppReader: Sendable {
    /// A dead volume holds up only the reading that asked for that place. LiveChanges allows two readings
    /// at once, each asking for one place at a time.
    private static let places = DispatchQueue(
        label: SightProduct.bundleIdentifierPrefix + ".sampling.app-places", qos: .utility, attributes: .concurrent
    )
    private let checks: SignatureChecks
    private let reading: @Sendable (URL, AppleAnchorCheck.Extent) -> AppleAnchorCheck.AppOnDisk?

    /// Makes a reader.
    public init() {
        self.init(checks: .shared) { AppleAnchorCheck.app(at: $0, checking: $1) }
    }

    init(
        checks: SignatureChecks,
        reading: @escaping @Sendable (URL, AppleAnchorCheck.Extent) -> AppleAnchorCheck.AppOnDisk?
    ) {
        self.checks = checks
        self.reading = reading
    }

    static func resolve<Value: Sendable>(_ work: @escaping @Sendable () -> Value) async -> Value {
        await withCheckedContinuation { continuation in
            places.async { continuation.resume(returning: work()) }
        }
    }

    /// The app whose bundle is at `url`, or `nil` where there is none. A folder that is not called an app is none,
    /// however it is built: a place on the list of browsers stands for everything in it, so it may never be a folder
    /// that holds other apps.
    ///
    /// One that cannot be read as code is an app all the same, with a place and no signature: its program may be one
    /// that may be run and not read. So is one that lies where Sight may not look.
    public func app(at url: URL) async -> InstalledApp? {
        guard let place = await Self.resolve({ AppPlace(url) }), Self.isCalledAnApp(place.path) else {
            return nil
        }
        return await app(at: place)
    }

    private func app(at place: AppPlace) async -> InstalledApp {
        switch place {
        case let .found(path): await read(at: path) ?? Self.unread(at: path)
        case let .closed(path): Self.unread(at: path)
        }
    }

    /// The person's default browser, from what macOS named as the app that opens web links, or `nil` where it named
    /// none.
    ///
    /// What macOS named is followed to where it is, through any link, since what runs there runs under that path. What
    /// is there is judged by one rule, since no place may hold other apps: it is the browser where it is called an app,
    /// also where Sight may not look at it, or where everything in it passes the strict check as one app in a
    /// `Contents`, which finds whatever lies beside it. That check passes only one that is signed with a certificate
    /// that Apple issued. Anything else is not one app, as far as anyone can tell.
    ///
    /// Where nothing is, not even a link, the path is given as one that is gone: whoever asks may know it.
    public func defaultBrowser(named url: URL?) async -> DefaultBrowser {
        guard let url else { return .notNamed }
        guard let there = await Self.resolve({ AppPlace(url) }) else {
            return await Self.resolve {
                AppPlace.gone(url).map { .gone(ObservedString($0)) } ?? .notOneApp
            }
        }
        if Self.isCalledAnApp(there.path) {
            return await .app(app(at: there))
        }
        // A timeout cannot establish that the folder holds just one app (store.md §19.1).
        guard case let .found(place) = there, let app = await read(at: place, checking: .everything)
        else { return .notOneApp }
        return Self.hasContents(app) ? .app(app) : .notOneApp
    }

    /// The app that is at a place now, where an app was found before: with that place, or with the one that a link
    /// leads to, as the kernel spells it. `nil` where nothing is, or where a link leads to something that is not called
    /// an app.
    ///
    /// The place itself need not be called one, as that of a default browser need not. Whatever is there is then given,
    /// also where it would no longer pass as a default browser: the place is on the list as it is, and this only says
    /// who signs there today.
    ///
    /// No more is read than that needs. Of an app at the place itself it is who signed its program, and where that is.
    /// Of one that a link leads to it is nothing but where. Its name is that of its folder.
    public func currentApp(at place: ObservedString) async -> InstalledApp? {
        guard !place.isTruncated, let now = await Self.resolve({ AppPlace(URL(filePath: place.untrusted)) })
        else { return nil }
        if now == .found(place.untrusted), let found = await read(at: now.path, isNamed: false) {
            return found
        }
        guard now.path == place.untrusted || Self.isCalledAnApp(now.path) else { return nil }
        return Self.unread(at: now.path)
    }

    /// Only the model leaves the worker. A check left behind has no say in this list or any later one.
    private func read(
        at place: String, checking extent: AppleAnchorCheck.Extent = .ownProgram, isNamed: Bool = true
    ) async -> InstalledApp? {
        /// An unfinished check of a kept app must be distinguishable from an ordinary failure to read it.
        /// A folder without the app suffix still needs a successful strict check.
        @Sendable func limited() -> InstalledApp? {
            guard extent == .ownProgram else { return nil }
            return InstalledApp(uncheckedAt: ObservedString(place), name: ObservedString(Self.folderName(of: place)))
        }
        return await withCheckedContinuation { continuation in
            checks.schedule(ifFull: { continuation.resume(returning: limited()) }, next: {
                SignatureChecks.Read<InstalledApp?>(
                    program: .app(Array(place.utf8)),
                    work: {
                        guard let found = reading(URL(filePath: place), extent),
                              extent == .ownProgram || found.passedStrictCheck else { return nil }
                        return Self.app(found, at: place, isNamed: isNamed)
                    },
                    answer: { continuation.resume(returning: $0 ?? limited()) },
                    returnedLate: { checks.noteLateApp() }
                )
            })
        }
    }

    private static func isCalledAnApp(_ place: String) -> Bool {
        place.lowercased().hasSuffix(".app")
    }

    /// Whether an app's own program lies in its `Contents`. An app without one seals whatever is put into its folder,
    /// and passes the strict check with other apps in it.
    private static func hasContents(_ app: InstalledApp) -> Bool {
        app.program.untrusted.utf8.starts(with: (app.place.untrusted + "/Contents/").utf8)
    }

    private static func app(
        _ found: AppleAnchorCheck.AppOnDisk,
        at place: String,
        isNamed: Bool = true
    ) -> InstalledApp {
        InstalledApp(
            place: ObservedString(place),
            name: ObservedString((isNamed ? name(from: found.properties) : nil) ?? folderName(of: place)),
            program: ObservedString(found.program.flatMap { AppPlace($0)?.path } ?? place),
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

    /// What an app calls itself, or `nil` where it says nothing.
    private static func name(from properties: NSDictionary?) -> String? {
        ["CFBundleDisplayName", "CFBundleName"].lazy.compactMap { properties?[$0] as? String }.first { !$0.isEmpty }
    }

    private static func folderName(of place: String) -> String {
        URL(filePath: place).deletingPathExtension().lastPathComponent
    }

    /// The signature in the words of the model, or `nil` for one with no identifier: such an app counts as one that
    /// could not be read. A program that runs can be nobody's, since the kernel is asked too
    /// (`AppleAnchorCheck.namingNobody`). Of a file nobody can say so. A browser's that is being written has no
    /// identifier either, and the system can give the same status for it as for one that nobody signed
    /// (docs/engineering/store.md §19.1).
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
