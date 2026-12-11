// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightSampling

public extension SamplingProvider {
    /// A sampling provider that reads this Mac: every account's processes, the person's own processes' sockets, and
    /// who signed each program, through the live readers, and the focus processes' children through the live fork
    /// watch, with connection identifiers from a random base. It does not look until it is turned on (`switchOn()`).
    static func live() -> SamplingProvider {
        let person = LiveProcessReader.currentUserID
        return SamplingProvider(
            configuration: SamplingConfiguration(personUserID: person, connectionIDBase: UUID()),
            processes: LiveProcessReader(personUserID: person),
            sockets: LiveSocketReader(),
            signing: SigningQueue(reader: LiveSigningReader()),
            queue: SerialReadQueue(),
            clock: LiveSamplingClock(),
            forkWatch: LiveForkWatch(personUserID: person),
            roundQueue: SerialReadQueue(qualityOfService: .userInitiated, label: "rounds")
        )
    }
}
