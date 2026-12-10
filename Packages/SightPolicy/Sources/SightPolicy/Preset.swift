// SPDX-License-Identifier: Apache-2.0

import SightCore

/// A starting point for a scope, as plain data the person can read and edit (SCP-2): the rows of policy-engine §3.
///
/// Presets are data in the code, not read from anywhere, so a preset cannot be decoded. A preset only fills the May
/// reach list and the setting for something new. "Services learned for this project
/// during Watch" are not part of it: the learning summary adds them as plain entries (M3-13).
public struct Preset: Sendable, Hashable {
    /// Which row it is.
    public let key: PresetKey

    /// What the actor may reach.
    public let mayReach: [ScopeEntry]

    /// What to do with a destination outside the scope.
    public let onNew: OnNew

    /// This Mac only, outbound: loopback and the unspecified addresses.
    private static let thisMac = AddressRange.thisMac.map { ScopeEntry(.range($0)) }

    /// The agent's model provider; code hosting; package registries; documentation; this Mac only. The score decides
    /// between Note and Hold.
    public static let codingAgent = Preset(
        key: .codingAgent,
        mayReach: [
            ScopeEntry(.ownModelProvider),
            ScopeEntry(.category(.codeHosting)),
            ScopeEntry(.category(.packageRegistries)),
            ScopeEntry(.category(.documentation)),
        ] + thisMac,
        onNew: .scored
    )

    /// The agent's own model provider and this Mac only. Anything else is stopped.
    public static let modelOnly = Preset(
        key: .modelOnly,
        mayReach: [ScopeEntry(.ownModelProvider)] + thisMac,
        onNew: .stop
    )

    /// Everything, with first contacts noted.
    public static let trusted = Preset(
        key: .trusted,
        mayReach: [ScopeEntry(.anywhere)],
        onNew: .note
    )

    /// Its model provider; the services it is connected to; inbound flows from this Mac only. Anything else is held.
    public static let assistantBot = Preset(
        key: .assistantBot,
        mayReach: [
            ScopeEntry(.ownModelProvider),
            ScopeEntry(.connectedServices),
        ] + AddressRange.thisMac.map { ScopeEntry(.range($0), direction: .inbound) },
        onNew: .hold
    )

    /// Nothing yet: the person sets the list. Until then the score decides, as for any destination outside a scope.
    public static let custom = Preset(
        key: .custom,
        mayReach: [],
        onNew: .scored
    )

    /// Every preset, in the order of policy-engine §3.
    public static let all: [Preset] = [codingAgent, modelOnly, trusted, assistantBot, custom]

    /// The preset a key names.
    public static func named(_ key: PresetKey) -> Preset {
        switch key {
        case .codingAgent: codingAgent
        case .modelOnly: modelOnly
        case .trusted: trusted
        case .assistantBot: assistantBot
        case .custom: custom
        }
    }

    /// A scope made from the preset, with empty Always ask and Never lists.
    public func scope(id: ScopeID, owner: ActorRef, project: ProjectID?) -> Scope {
        Scope(
            id: id,
            owner: owner,
            project: project,
            mayReach: mayReach,
            alwaysAsk: [],
            never: [],
            onNew: onNew,
            preset: key
        )
    }
}
