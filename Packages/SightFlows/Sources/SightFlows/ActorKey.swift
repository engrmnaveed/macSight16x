// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// Who an actor is, as the store keys it: one rule, from an attribution, for every case of `AttributedActor`.
///
/// Two attributions of the same actor give the same key: an agent's sessions share its registry key whatever their
/// roots, and an app, a program, macOS and an actor nothing is known about each key on what the attribution says of
/// them. Two different actors give different keys, with one exception: two paths cut at `ObservedString.byteLimit`
/// that share their first bytes share a key, since the cut keeps no more of them (the sampler's paths are shorter than
/// the limit). The store mints one `ActorID` per key. This is the one place the rule is written, so M2-12 can change it
/// here.
///
/// Text is keyed by its bytes, never as Swift compares text: a registry key byte for byte, as `SessionRoot` compares
/// it, and a path as the provider reported it, with no resolving of links and no folding of case or Unicode form. So
/// one app reported in two spellings of its path (two Unicode forms of one name, or a path through a firmlink) is two
/// actors. **Verify** on the test Mac which spellings a provider reports for one program.
///
/// The key holds observed paths (an app's bundle location, a program's path), so it prints as a placeholder.
public struct ActorKey: Sendable, Hashable {
    /// What a key is made of.
    public enum Kind: Sendable, Hashable, CaseIterable, FlowCoded {
        /// An agent or a bot, by its registry key, the bytes the registry gave.
        case registryAgent
        /// An app, by where its bundle is. A location, not an identity (`AttributedActor.app(bundlePath:)`).
        case appBundle
        /// A program, by its path.
        case programPath
        /// macOS itself. One actor, with no payload.
        case system
        /// Nothing is known, by the reason: one byte, the reason's `UnknownCode`.
        case notKnown

        /// 0 a registry agent, 1 an app's bundle, 2 a program's path, 3 macOS, 4 not known.
        public var code: Int64 {
            switch self {
            case .registryAgent: 0
            case .appBundle: 1
            case .programPath: 2
            case .system: 3
            case .notKnown: 4
            }
        }
    }

    /// What the key is made of.
    public let kind: Kind

    /// The key's bytes: a registry key's or a path's UTF-8, nothing for macOS, the reason's code for not known.
    /// Untrusted where it is a path.
    public let payload: [UInt8]

    /// Whether the path was cut at `ObservedString.byteLimit`. A cut path and a whole one are two keys; two cut paths
    /// with the same first bytes are one.
    public let isTruncated: Bool

    /// The bytes of where the actor is, or `nil` for one that is no app and no program. Untrusted.
    var path: [UInt8]? {
        switch kind {
        case .appBundle, .programPath: payload
        case .registryAgent, .system, .notKnown: nil
        }
    }

    /// The key of the actor an attribution names.
    public init(of actor: AttributedActor) {
        switch actor {
        case let .session(root):
            self.init(checked: .registryAgent, payload: Array(root.agent.rawValue.utf8), isTruncated: false)
        case let .app(bundlePath):
            self.init(
                checked: .appBundle,
                payload: Array(bundlePath.untrusted.utf8),
                isTruncated: bundlePath.isTruncated
            )
        case .system:
            self.init(checked: .system, payload: [], isTruncated: false)
        case let .program(path):
            self.init(checked: .programPath, payload: Array(path.untrusted.utf8), isTruncated: path.isTruncated)
        case let .notKnown(reason):
            self.init(checked: .notKnown, payload: [UInt8(UnknownCode(reason).code)], isTruncated: false)
        }
    }

    /// Reads a stored key, or refuses bytes that do not fit its kind: text that is not UTF-8, a path longer than an
    /// observed text is kept, a cut key that is not a path, a payload for macOS, or a reason other than the two an
    /// attribution gives (not covered, not reported).
    public init(kind: Kind, payload: [UInt8], isTruncated: Bool) throws(FlowValueRefusal) {
        guard Self.fits(kind, payload: payload, isTruncated: isTruncated) else { throw .malformedKey }
        self.init(checked: kind, payload: payload, isTruncated: isTruncated)
    }

    private init(checked kind: Kind, payload: [UInt8], isTruncated: Bool) {
        self.kind = kind
        self.payload = payload
        self.isTruncated = isTruncated
    }

    /// Whether stored bytes are a key `init(of:)` could have made.
    private static func fits(_ kind: Kind, payload: [UInt8], isTruncated: Bool) -> Bool {
        switch kind {
        case .registryAgent:
            !isTruncated && isText(payload)
        case .appBundle, .programPath:
            payload.count <= ObservedString.byteLimit && isText(payload)
        case .system:
            !isTruncated && payload.isEmpty
        case .notKnown:
            !isTruncated && payload.count == 1 && UnknownCode(rawValue: Int64(payload[0]))?.reason != nil
        }
    }

    private static func isText(_ bytes: [UInt8]) -> Bool {
        String(validating: bytes, as: UTF8.self) != nil
    }
}

extension ActorKey: RedactedPrinting {
    /// A fixed placeholder. The path is never printed.
    public static let placeholder = "<actor key>"
}
