// SPDX-License-Identifier: Apache-2.0

import CryptoKit
import Foundation
import SightActorsCore

public extension AgentKey {
    /// The key of the agent the person says a program with this signature is: `told-` and the first 32 digits of a
    /// SHA-256 digest of the signature.
    ///
    /// It is of the signature alone, so an answer taken back and given again leads to the same history and scopes. No
    /// registry file may list such a key. It names nobody to a reader, but it is no secret: whoever knows a team and an
    /// identifier can work it out.
    init(toldFor signature: ProgramSignature) {
        // A colon is in neither text, so no two signatures give one input.
        let input = "told-agent-1:" + signature.team.untrusted + ":" + signature.signingIdentifier.untrusted
        let digits = SHA256.hash(data: Data(input.utf8)).prefix(16).map { byte in
            let digits = String(byte, radix: 16)
            return digits.utf8.count == 1 ? "0" + digits : digits
        }
        self.init(rawValue: Self.toldPrefix + digits.joined())
    }
}
