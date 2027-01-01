// SPDX-License-Identifier: Apache-2.0

import CryptoKit
import Foundation
import SightActorsCore
import SightActorsSessions
import SightCore
import SightExplain
import SightNet

/// Live classification, pages and Settings share the checked suffix list. Demo mode supplies its own bundle.
struct ActivityContext: Sendable {
    /// The registry in use, or `nil` when the bundled copy was missing or refused.
    let registry: AgentRegistry?

    /// The sentences' context: the registry's reserved names, the suffix list and the person's formatter.
    let sentences: SentenceContext

    private static var log: SightLog {
        SightLog(.app)
    }

    static let live = bundled(in: .main)

    static func bundled(in bundle: Bundle) -> ActivityContext {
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
