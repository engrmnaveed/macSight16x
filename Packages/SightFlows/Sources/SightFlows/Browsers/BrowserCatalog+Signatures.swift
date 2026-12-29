// SPDX-License-Identifier: Apache-2.0

import SightActorsCore

public extension BrowserCatalog {
    /// The signatures of Sight's own list, as the pair takes them (`AgentsAndBrowsers`): each program once with every
    /// name its file was read under.
    var signatures: [BrowserSignature] {
        entries.flatMap { entry in
            entry.programs.flatMap { program in
                program.fileNames.map { name in
                    BrowserSignature(
                        teamIdentifier: program.team?.untrusted,
                        signingIdentifier: program.signingIdentifier.untrusted,
                        programName: name.untrusted,
                        kind: entry.kind
                    )
                }
            }
        }
    }
}
