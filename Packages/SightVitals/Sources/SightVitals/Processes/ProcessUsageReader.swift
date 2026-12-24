// SPDX-License-Identifier: Apache-2.0

import Darwin
import SightCore
import Synchronization

/// Reads one pass over the process list. The seam where a reader with more reach, such as the root helper planned for
/// milestone M4, can take the place of the one that reads through `libproc` as the person's own account.
protocol ProcessUsageReader: Sendable {
    /// Reads every process it may, once.
    func read() async throws(SampleFailure) -> ProcessPass

    /// Lets go of what it keeps of the processes read, which the next pass then looks up again. Returns at once.
    func forget()
}

/// Reads the process list through `libproc`, off the shared pool, as the account Sight runs under.
final class LibprocProcessReader: ProcessUsageReader {
    private let system: any ProcessSystem
    private let user: uid_t?
    private let scope: ProcessUsageScope
    private let reads: OffPoolReader
    private let cache = Mutex(ProcessIdentityCache())

    /// Makes a reader for this Mac: the person's own processes, unless Sight runs as root, when it reads them all.
    convenience init() {
        let user = geteuid()
        self.init(system: LibprocSystem(), user: user == 0 ? nil : user)
    }

    /// Makes a reader that makes its calls through `system` and asks only `user`'s processes, or every process when
    /// `user` is `nil`.
    init(system: any ProcessSystem, user: uid_t?) {
        self.system = system
        self.user = user
        scope = user == nil ? .allProcesses : .sameUser
        reads = OffPoolReader(label: SightProduct.bundleIdentifierPrefix + ".vitals.processes")
    }

    /// How many processes the reader holds the identity of.
    var heldProcesses: Int {
        cache.withLock { $0.count }
    }

    func read() async throws(SampleFailure) -> ProcessPass {
        try await reads.run { [self] () throws(SampleFailure) -> ProcessPass in
            let pass = cache.withLock { cache in
                ProcessPassReader.read(from: system, user: user, scope: scope, cache: &cache)
            }
            guard let pass else { throw .readFailed }
            return pass
        }
    }

    func forget() {
        // Not waited for while a pass is being made, which can hang: what it looks up is what runs now.
        _ = cache.withLockIfAvailable { $0 = ProcessIdentityCache() }
    }
}
