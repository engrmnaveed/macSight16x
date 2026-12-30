// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// The places on a list of browsers, each with everybody who signs the programs of a browser there.
///
/// A place covers a program that is in it, or that an app in it started, by that program's own signature. Anybody can
/// put a program into a copy of a browser, or have a browser start one.
///
/// **Verify** with real browsers that each program of a listed one is signed by its listed team, and that what is read
/// of a program with a half for each kind of processor is the signature of the half that runs (store.md §15.9).
struct BrowserPlaces: Sendable, Hashable {
    /// The signers by the path of the place. There is more than one where two apps were at one place, one after the
    /// other.
    private var signers: [[UInt8]: Set<BrowserSigner>] = [:]

    init(_ places: some Sequence<BrowserPlace>) {
        for place in places {
            signers[place.path, default: []].insert(place.signer)
        }
    }

    /// Everything that either has, with the signers of both where they have the same place.
    func union(_ other: BrowserPlaces) -> BrowserPlaces {
        var both = self
        both.signers.merge(other.signers) { $0.union($1) }
        return both
    }

    /// Whether a path is one of the places or lies inside one, whoever signs there.
    func hold(_ path: some Collection<UInt8>) -> Bool {
        !signers(at: path).isEmpty
    }

    /// Whether a program at a path, or one that an app at that path started, is known to be a browser's: by its own
    /// signature, or by the place alone where nobody can tell who signs there. One whose signature is not there is not
    /// known to be.
    func cover(_ path: some Collection<UInt8>, signing: FlowFact<SigningIdentity>) -> Bool {
        signers(at: path).contains { signer in
            signer == .notKnown || signing.value.map { BrowserRule.isSigned($0, by: signer) } ?? false
        }
    }

    /// Whether a path is one place or lies inside it.
    static func lies(_ path: some Collection<UInt8>, in place: [UInt8]) -> Bool {
        let rest = path.dropFirst(place.count).first
        return path.starts(with: place) && (rest == nil || rest == slash)
    }

    /// The signers of every place that a path is or lies in, cut only at a slash.
    private func signers(at path: some Collection<UInt8>) -> Set<BrowserSigner> {
        guard !signers.isEmpty else { return [] }
        let bytes = Array(path)
        let ends = bytes.indices.filter { bytes[$0] == Self.slash } + [bytes.endIndex]
        return ends.reduce(into: []) { $0.formUnion(signers[Array(bytes[..<$1])] ?? []) }
    }

    private static let slash = UInt8(ascii: "/")
}

extension BrowserPlaces: RedactedPrinting {
    /// A fixed placeholder. The paths are never printed.
    static let placeholder = "<browser places>"
}
