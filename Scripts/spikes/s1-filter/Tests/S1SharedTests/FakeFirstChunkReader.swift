// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import S1Shared
import Synchronization

/// A stand-in for the filter's first-chunk reader: keeps every head it is handed, in order, and answers as the filter's
/// own reader does, or with the one answer it is given.
final class FakeFirstChunkReader: FirstChunkReading {
    private let handed = Mutex<[ChunkHead]>([])
    private let answer: FirstChunk?

    init(answer: FirstChunk? = nil) {
        self.answer = answer
    }

    func firstChunk(_ head: ChunkHead) -> FirstChunk {
        handed.withLock { $0.append(head) }
        return answer ?? LiveFirstChunkReader().firstChunk(head)
    }

    /// Every head handed over so far.
    var heads: [ChunkHead] {
        handed.withLock { $0 }
    }
}

/// The two locks the data callbacks take, as `FilterCore` holds them, and the lines the callbacks run with them
/// (`DataCallbacks.record`), with a stand-in for the reader of a first chunk.
final class DataCallbackHarness: Sendable {
    private let locked = Mutex(FilterState(tableBits: 8, batchCapacity: 8))
    private let modes = Mutex(ModeState())
    let reader: FakeFirstChunkReader

    init(reader: FakeFirstChunkReader = FakeFirstChunkReader()) {
        self.reader = reader
    }

    /// How often a chunk's bytes were read: how many heads were handed to the reader.
    var reads: Int {
        reader.heads.count
    }

    /// The state as it is now.
    var state: FilterState {
        locked.withLock { $0 }
    }

    /// Changes the state as a caller other than a data callback does.
    func change(_ body: (inout FilterState) -> Void) {
        locked.withLock { body(&$0) }
    }

    /// Records a new flow, watched as `plan` says, and asked to be reported while it is open at `rate`.
    func recordNewFlow(_ flow: NewFlow, watched plan: PeekPlan?, reporting rate: ReportRate = .never) {
        change { $0.recordNewFlow(flow, began: 0, watched: plan, reporting: rate) }
    }

    /// Records a chunk as a data callback does, with `mode` set just before, or no mode in force when it is `nil`.
    func record(_ callback: DataCallback, key: FlowKey, chunk: Data, mode: ModeInForce?) -> DataStep {
        modes.withLock { modes in
            modes.end()
            if let mode {
                _ = modes.set(mode.mode, scope: mode.scope, now: continuousNanoseconds())
            }
        }
        return DataCallbacks.record(
            callback, key: key, chunk: chunk, began: uptimeNanoseconds(), modes: modes, state: locked, reader: reader
        )
    }

    /// The mode in force, as `handleNewFlow` and the data callbacks ask for it.
    func modeNow() -> ModeInForce {
        DataCallbacks.modeNow(modes)
    }
}

extension FirstChunk {
    /// The facts of a whole chunk, read as the filter reads one: from its head alone.
    static func of(_ chunk: Data) -> FirstChunk {
        of(ChunkHead(chunk))
    }
}

extension ChunkHead {
    /// The five places of the head, as an array, for a test to compare.
    var places: [UInt8] {
        bytes.indices.map { bytes[$0] }
    }
}
