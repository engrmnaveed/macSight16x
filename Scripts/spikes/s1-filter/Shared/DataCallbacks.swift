// SPDX-License-Identifier: Apache-2.0

import Foundation
import Synchronization

// The body of the provider's four data callbacks: the mode in force read, then the chunk counted and answered under the
// `state` lock. It stands here, and not in Filter/, so that the package's tests drive the lines the filter runs, with a
// chunk and both locks; and the reading of a first chunk stands behind `FirstChunkReading`, so that a test can put a
// reader of its own there, count its calls and see all it is handed.
//
// The chunk goes no further than `DataCallbacks.record`. The state is given its length, and the reader a `ChunkHead`:
// the length again, and a copy of the chunk's first five bytes. Neither has a way to a later byte.

/// What the first-chunk reader is handed of a chunk: its length, and its first five bytes, or as many as it has.
struct ChunkHead: Sendable {
    /// The most bytes a head holds: the header of a TLS record.
    static let capacity = 5

    /// The chunk's length in bytes, however few of them the head holds.
    let length: Int
    /// The chunk's first bytes, in order, and zero in the places of those a shorter chunk does not have.
    let bytes: InlineArray<5, UInt8>

    /// The head of a chunk. Reads its first five bytes, or as many as it has, with `Data`'s own bounds-checked
    /// indexing, and no other; each index counts from the chunk's own first one, so that a slice gives the same head as
    /// a copy of it. Allocates nothing.
    init(_ chunk: Data) {
        var bytes = InlineArray<5, UInt8>(repeating: 0)
        for place in 0 ..< min(Self.capacity, chunk.count) {
            bytes[place] = chunk[chunk.startIndex + place]
        }
        length = chunk.count
        self.bytes = bytes
    }
}

/// The reading of a flow's first outbound chunk, from its head alone, behind a seam so that tests can stand in for it.
protocol FirstChunkReading: Sendable {
    /// What a chunk says, from its length and its first bytes.
    func firstChunk(_ head: ChunkHead) -> FirstChunk
}

/// The filter's reader: `FirstChunk.of`, and nothing else.
struct LiveFirstChunkReader: FirstChunkReading {
    func firstChunk(_ head: ChunkHead) -> FirstChunk {
        FirstChunk.of(head)
    }
}

/// What the provider's data callbacks do between the system's call and the verdict.
enum DataCallbacks {
    /// The data mode in force now: the continuous clock, then the `modes` lock, held to compare two numbers.
    /// `handleNewFlow` asks the same question the same way.
    static func modeNow(_ modes: borrowing Mutex<ModeState>) -> ModeInForce {
        let now = continuousNanoseconds()
        return modes.withLock { $0.current(now: now) }
    }

    /// Counts a data callback's call and gives its answer in the mode in force (`FilterState.recordData`), with the
    /// flow's key and the chunk, empty for the complete callbacks: the `modes` lock, then the `state` lock once.
    ///
    /// The chunk is counted by its length. Its head is made, and handed to `reader`, only when it is the first outbound
    /// chunk of a flow the first-bytes mode watched, which the table says under the lock; no other chunk has a byte
    /// read. Allocates nothing.
    static func record( // swiftlint:disable:this function_parameter_count
        _ callback: DataCallback,
        key: FlowKey,
        chunk: Data,
        began: UInt64,
        modes: borrowing Mutex<ModeState>,
        state: borrowing Mutex<FilterState>,
        reader: some FirstChunkReading
    ) -> DataStep {
        let mode = modeNow(modes)
        return state.withLock { state in
            state.recordData(callback, key: key, shown: chunk.count, mode: mode, began: began) {
                reader.firstChunk(ChunkHead(chunk))
            }
        }
    }
}
