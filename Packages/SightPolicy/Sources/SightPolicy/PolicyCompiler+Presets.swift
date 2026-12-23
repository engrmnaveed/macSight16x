// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

public extension PolicyCompiler {
    /// The preset an actor with no scope at all starts on, when an answer or an action adds an entry for it: the
    /// registry's for an agent or bot, else Custom, under which the score decides.
    func startingPreset(of owner: ActorRef) -> PresetKey {
        registryPresets[owner] ?? .custom
    }
}

extension PolicyCompiler {
    /// The preset each agent and bot of the registry starts on. An app has no scope unless the person gives it one, so
    /// an entry of that kind has none here.
    var registryPresets: [ActorRef: PresetKey] {
        let entries = registry.entries.filter { $0.kind != .app }
        return Dictionary(entries.compactMap { entry in
            (try? ActorRef.agent(key: entry.key)).map { ($0, PresetKey(entry.defaultScope)) }
        }) { first, _ in first }
    }
}
