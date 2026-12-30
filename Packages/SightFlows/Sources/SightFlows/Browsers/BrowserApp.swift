// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightActorsCore
import SightCore

/// An app that is, or was, on the list of browsers without being on Sight's own: where it is, who signed it and what it
/// calls itself.
///
/// Two are equal only byte for byte, as a list of browsers compares places.
public struct BrowserApp: Sendable {
    /// Where its bundle is: an absolute path with no slash at its end. Untrusted.
    public let place: ObservedString

    /// What it calls itself, to be shown and nothing else. Untrusted.
    public let name: ObservedString

    /// The checked signature of its own program with that program's file name, or `nil` where there is none to know it
    /// by. It then is known by its place alone.
    public let signature: BrowserSignature?

    /// An app as it was found, or `nil` where its place cannot name a bundle: a relative path, `/` itself, one with a
    /// `..` in it, or one that was cut.
    ///
    /// Its signature is kept only where it passed the checks that let a program be known by one (`ProgramSignature`),
    /// and where the program that was checked lies in the bundle. Both paths are compared in their plain form.
    public init?(place: ObservedString, name: ObservedString, program: ObservedString, signing: SigningIdentity?) {
        guard let place = Self.plain(place) else { return nil }
        self.init(checkedPlace: place, name: name, signature: signing.flatMap { signing in
            Self.signature(ofProgramAt: program, in: place, signing: signing)
        })
    }

    /// The same of an app as macOS was asked for it.
    public init?(_ found: InstalledApp) {
        self.init(place: found.place, name: found.name, program: found.program, signing: found.signing)
    }

    /// An app read back from where it was stored, or `nil` where the place is none it could have been stored with. For
    /// the store of the person's browsers and nobody else: it cannot know whether the signature was ever checked.
    public init?(storedPlace: String, name: ObservedString, signature: BrowserSignature?) {
        guard let place = Self.plain(ObservedString(storedPlace)), BrowserRule.isSameText(place, .init(storedPlace))
        else { return nil }
        self.init(checkedPlace: place, name: name, signature: signature)
    }

    /// The same app where a link at its place leads, or `nil` where that is no place an app can have. Whoever is there
    /// now was not read again: what is known of the app is what is kept of it.
    func moved(to place: ObservedString) -> BrowserApp? {
        Self.plain(place).map { BrowserApp(checkedPlace: $0, name: name, signature: signature) }
    }

    /// The name loses its mark where it was cut. Nobody is told by more than 4,096 bytes of it.
    private init(checkedPlace: ObservedString, name: ObservedString, signature: BrowserSignature?) {
        place = checkedPlace
        self.name = ObservedString(name.untrusted)
        self.signature = signature
    }

    /// An absolute path in its plain form: one slash between two parts, none at the end, and no `.` among them. One
    /// that names nothing below `/`, was cut or holds a NUL has none. Nor has one with a `..`: it says that it lies in
    /// a folder and leads out of it.
    private static func plain(_ path: ObservedString) -> ObservedString? {
        let text = path.untrusted.utf8
        let slash = UInt8(ascii: "/")
        guard !path.isTruncated, text.first == slash, !text.contains(0) else { return nil }
        let parts = text.split(separator: slash).filter { !$0.elementsEqual(".".utf8) }
        guard !parts.isEmpty, !parts.contains(where: { $0.elementsEqual("..".utf8) }) else { return nil }
        return String(bytes: parts.flatMap { [slash] + $0 }, encoding: .utf8).map { ObservedString($0) }
    }

    /// Whether a program lies in the app's bundle, by its path in its plain form.
    func holds(_ program: ObservedString) -> Bool {
        Self.holds(program, in: place)
    }

    private static func holds(_ program: ObservedString, in place: ObservedString) -> Bool {
        plain(program).map { BrowserPlaces.lies($0.untrusted.utf8, in: Array(place.untrusted.utf8)) } ?? false
    }

    private static func signature(
        ofProgramAt program: ObservedString,
        in place: ObservedString,
        signing: SigningIdentity
    ) -> BrowserSignature? {
        guard let program = plain(program), holds(program, in: place),
              let known = ProgramSignature(ofProgramAt: program, signing: signing),
              let file = program.untrusted.utf8.split(separator: UInt8(ascii: "/")).last,
              let name = String(bytes: file, encoding: .utf8)
        else { return nil }
        return BrowserSignature(
            teamIdentifier: known.team.untrusted,
            signingIdentifier: known.signingIdentifier.untrusted,
            programName: name
        )
    }
}

extension BrowserApp: Hashable {
    /// Everything it holds, as bytes.
    private var bytes: [[UInt8]?] {
        let signed = [signature?.teamIdentifier, signature?.signingIdentifier, signature?.programName]
        return ([place.untrusted, name.untrusted] + signed).map { $0.map { Array($0.utf8) } }
    }

    /// Whether two are the same byte for byte.
    public static func == (left: BrowserApp, right: BrowserApp) -> Bool {
        left.bytes == right.bytes
    }

    /// Hashes the bytes that `==` compares.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(bytes)
    }
}

extension BrowserApp: RedactedPrinting {
    /// A fixed placeholder. The place and the names are never printed.
    public static let placeholder = "<browser app>"
}
