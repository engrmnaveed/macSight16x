// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
@testable import SightVitals
import Synchronization
import Testing

/// Made-up drives and volumes for the disk tests. Names, UUIDs and paths are invented; none comes from a real Mac.
enum DiskFixtures {
    static let megabyte: UInt64 = 1_000_000

    static func drive(
        _ name: String,
        id registryID: UInt64 = 1,
        read bytesRead: UInt64? = 0,
        written bytesWritten: UInt64? = 0,
        location: Observed<DriveLocation> = .known(.builtIn),
        isVirtual: Observed<Bool> = .known(false)
    ) -> DriveSnapshot.Drive {
        DriveSnapshot.Drive(
            name: ObservedString(name),
            registryID: registryID,
            location: location,
            isVirtual: isVirtual,
            bytesRead: bytesRead,
            bytesWritten: bytesWritten
        )
    }

    static func diskImage(_ name: String, id registryID: UInt64, read bytesRead: UInt64) -> DriveSnapshot.Drive {
        drive(name, id: registryID, read: bytesRead, location: .unknown(.notReported), isVirtual: .known(true))
    }

    static func volume(
        _ name: String,
        at path: String,
        uuid: String? = nil,
        total: Int64? = 1_000_000_000_000,
        free: Int64? = 400_000_000_000,
        available: Int64? = 420_000_000_000,
        isStartup: Bool = false
    ) -> VolumeSnapshot.Volume {
        VolumeSnapshot.Volume(
            mountPath: ObservedString(path),
            uuid: uuid.map(ObservedString.init),
            name: .known(ObservedString(name)),
            isStartup: .known(isStartup),
            isInternal: .known(isStartup),
            isRemovable: .known(false),
            isNetwork: .known(false),
            space: VolumeSnapshot.Space(total: total, free: free, available: available)
        )
    }

    static func networkVolume(_ name: String, at path: String) -> VolumeSnapshot.Volume {
        VolumeSnapshot.Volume(
            mountPath: ObservedString(path),
            uuid: nil,
            name: .known(ObservedString(name)),
            isStartup: .unknown(.notReported),
            isInternal: .unknown(.notReported),
            isRemovable: .unknown(.notReported),
            isNetwork: .known(true),
            space: nil
        )
    }

    static let startupUUID = "00000000-0000-4000-8000-000000000001"
    static let backupUUID = "00000000-0000-4000-8000-000000000002"
    static let otherBackupUUID = "00000000-0000-4000-8000-000000000003"

    static func named(_ text: String) -> MetricInstance {
        .named(ObservedString(text))
    }

    static func context(after seconds: Int64?, isContinuous: Bool = true) -> SampleContext {
        SampleContext(
            time: Date(timeIntervalSince1970: 1_780_000_000),
            sincePrevious: seconds.map { .seconds($0) },
            isContinuous: isContinuous
        )
    }

    /// Checks that readings claim no more than a source's table allows.
    static func expectHonest(
        _ readings: MetricReadings,
        _ coverage: [MetricName: Coverage],
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let contradictions = SourceCapabilities(coverage: coverage).contradictions(in: readings)
        #expect(
            contradictions.isEmpty,
            "Readings contradict the table: \(contradictions)",
            sourceLocation: sourceLocation
        )
    }
}

/// Hands out results one per call, then repeats the last. For readers the sources call synchronously.
final class Script<Value: Sendable>: Sendable {
    private let results: Mutex<[Result<Value, SampleFailure>]>
    private let calls = Mutex<[Bool]>([])

    init(_ results: [Result<Value, SampleFailure>]) {
        self.results = Mutex(results)
    }

    /// The argument each call was made with, for readers that take one.
    var arguments: [Bool] {
        calls.withLock { $0 }
    }

    func next(_ argument: Bool = false) throws(SampleFailure) -> Value {
        calls.withLock { $0.append(argument) }
        let result = results.withLock { results in
            results.count > 1 ? results.removeFirst() : results[0]
        }
        return try result.get()
    }
}
