// SPDX-License-Identifier: Apache-2.0

import SightActorsCore
import SightCore

/// The program a process runs, by what a list of browsers may ask of it: where it is and who signed it. A process can
/// run another in its own place (`exec`) and stays the same process, so two words about one may name two programs.
public struct FlowProgram: Sendable, Hashable {
    /// Where the program is. Untrusted.
    public let path: FlowFact<ObservedString>

    /// Who signed it.
    public let signing: FlowFact<SigningIdentity>

    /// Makes one from its parts.
    public init(path: FlowFact<ObservedString>, signing: FlowFact<SigningIdentity>) {
        self.path = path
        self.signing = signing
    }

    /// Whether what any list says of this program, now or later, goes for another word about the same process too: each
    /// fact of that one is known here, and is the same. One that only knows less is covered.
    public func covers(_ other: FlowProgram) -> Bool {
        if let given = other.signing.value {
            guard let own = signing.value, BrowserRule.isSameSigner(own, given) else { return false }
        }
        return !other.path.isKnown || BrowserRule.isSameText(path.value, other.path.value)
    }
}

public extension FlowProcess {
    /// The program it ran when this was said of it.
    var program: FlowProgram {
        FlowProgram(path: path, signing: signing)
    }
}

extension FlowAttribution {
    /// The connection's own program. Of one whose process is not known nothing is known.
    var program: FlowProgram {
        process?.program ?? FlowProgram(path: .unknown(.notReported), signing: .unknown(.notReported))
    }
}

extension FlowProgram: RedactedPrinting {
    /// A fixed placeholder. The path and the signature are never printed.
    public static let placeholder = "<program>"
}
