// SPDX-License-Identifier: Apache-2.0

import CryptoKit
import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
import SightExplain
import SightNet

/// What the sentences of Now, Activity, Agents, Network, Glance's agents and the hold prompt are made with, and the
/// names in Settings' list of browsers, read from the app's own resources when demo mode's first window is made or
/// Glance first opens, or at launch with `--demo-hold`, and never in live mode, which has no source of connections or
/// sessions yet and no such list (`DemoDay`; docs/engineering/views.md §13.5): the agent registry, checked against the
/// digest compiled into the app through `DataFileChooser`, and the public suffix list, which `SightNet` checks against
/// its own compiled digest. Either that is missing or refused is left out, as a sentence allows: with no registry, the
/// fixed reserved names alone; with no suffix list, every host read as its host.
///
/// No refreshed copy of the registry is offered yet: updating the data files is M6's. The reader of the registry for
/// the agents themselves is M2-06's last piece; whichever lands second reuses the other's.
struct ActivityContext: Sendable {
    /// The registry in use, or `nil` when the bundled copy was missing or refused.
    let registry: AgentRegistry?

    /// The sentences' context: the registry's reserved names, the suffix list and the person's formatter.
    let sentences: SentenceContext

    private static var log: SightLog {
        SightLog(.app)
    }

    /// Reads both files from the app's resources.
    static func bundled(in bundle: Bundle = .main) -> ActivityContext {
        let registryBytes = bytes(of: "agents", "json", in: bundle)
        let choice = DataFileChooser.choose(
            AgentRegistry.self,
            bundledBytes: registryBytes,
            compiledDigest: CompiledDigests.agents,
            refreshed: nil,
            accepted: AcceptedDataFiles()
        )
        choice.log()
        let registry = choice.inUse?.file
        let list = bytes(of: "public_suffix_list", "dat", in: bundle)
        let suffixes = PublicSuffixList(bundled: list, sha256: Array(SHA256.hash(data: list)))
        if let refusal = suffixes.refusal {
            log.error("The public suffix list was refused (\(refusal, privacy: .public)): hosts read as they are")
        }
        let sentences = SentenceContext(
            reserved: registry.map(ReservedNames.init(registry:)) ?? .withoutRegistry,
            suffixes: suffixes,
            formatter: SightFormatter(
                locale: .autoupdatingCurrent,
                calendar: .autoupdatingCurrent,
                timeZone: .autoupdatingCurrent
            )
        )
        return ActivityContext(registry: registry, sentences: sentences)
    }

    /// A resource's bytes, or none when it is not in the bundle.
    private static func bytes(of name: String, _ type: String, in bundle: Bundle) -> [UInt8] {
        guard let url = bundle.url(forResource: name, withExtension: type),
              let data = try? Data(contentsOf: url)
        else { return [] }
        return [UInt8](data)
    }
}
