// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import S1Shared
import Testing

/// The data callbacks' body: what of a chunk the first-chunk reader is handed, that its answer is the one counted, and
/// that the mode in force when the callback comes gives the step. `DataModeCountsTests` holds which chunks are read.
struct DataCallbacksTests {
    static let key = FlowKey(high: 1, low: 1)

    /// Bytes that no two places of a head share, none of them zero.
    static func bytes(_ count: Int) -> [UInt8] {
        (0 ..< count).map { UInt8(truncatingIfNeeded: $0 % 250 + 1) }
    }

    @Test func `a head holds a chunk's length and its first five bytes, with zero for those it does not have`() {
        for count in Array(0 ... 12) + [517, 16384, (1 << 20) + 1] {
            let bytes = Self.bytes(count)
            let head = ChunkHead(Data(bytes))
            #expect(head.length == count, "\(count)")
            #expect(head.places == Array((bytes.prefix(5) + [0, 0, 0, 0, 0]).prefix(5)), "\(count)")
        }
        #expect(ChunkHead.capacity == FirstChunk.headerLength)
        #expect(ChunkHead(Data()).bytes.count == ChunkHead.capacity)
    }

    @Test func `the head of a slice is the head of a copy of it`() {
        let whole = Data(Self.bytes(20))
        for start in 0 ... 20 {
            for end in start ... 20 {
                let slice = whole[start ..< end]
                let head = ChunkHead(slice)
                let copy = ChunkHead(Data(Array(slice)))
                #expect(head.length == end - start, "\(start) \(end)")
                #expect(head.places == copy.places, "\(start) \(end)")
            }
        }
    }

    @Test(arguments: [0, 1, 4, 5, 6, 517, 16384])
    func `the reader is handed the first outbound chunk's length and first five bytes, and nothing past them`(
        count: Int
    ) {
        let callbacks = DataCallbackHarness()
        callbacks.recordNewFlow(DataModeCountsTests.tlsFlow(Self.key), watched: .firstOutboundChunk(.kib16))
        let bytes = Self.bytes(count)
        let step = callbacks.record(.outbound, key: Self.key, chunk: Data(bytes), mode: DataModeCountsTests.first)
        #expect(step == .allowRest(reporting: .never))
        let heads = callbacks.reader.heads
        #expect(heads.count == 1)
        #expect(heads.first?.length == count)
        #expect(heads.first?.places == Array((bytes.prefix(5) + [0, 0, 0, 0, 0]).prefix(5)))
        // The chunk is counted by its whole length, which is all the state is given of it.
        #expect(callbacks.state.data.outboundBytes == UInt64(count))
        #expect(callbacks.state.data.largestChunk == UInt64(count))
    }

    @Test func `what is counted of a first chunk is the reader's answer`() {
        let reader = FakeFirstChunkReader(answer: FirstChunk(length: 77, kind: .handshake(recordLength: 11)))
        let callbacks = DataCallbackHarness(reader: reader)
        callbacks.recordNewFlow(DataModeCountsTests.tlsFlow(Self.key), watched: .firstOutboundChunk(.kib16))
        // Four bytes that are no handshake: the filter's own reader would say so.
        let chunk = Data([1, 2, 3, 4])
        let step = callbacks.record(.outbound, key: Self.key, chunk: chunk, mode: DataModeCountsTests.first)
        #expect(step == .allowRest(reporting: .never))
        let counts = callbacks.state.firstChunks.counts(.safari)
        #expect(counts.firstChunks == 1)
        #expect(counts.handshakes == 1)
        #expect(counts.wholeRecord == 1)
        #expect(counts.chunkLength.largest == 77)
        #expect(counts.recordLength.largest == 11)
        // The state's own count of the bytes shown is the chunk's length, whatever the reader says.
        #expect(callbacks.state.data.outboundBytes == 4)
    }

    @Test func `the filter's own reader is the first-chunk reading of the head, and nothing else`() {
        for row in FirstChunkTests.table {
            let head = ChunkHead(Data(row.bytes))
            let read = LiveFirstChunkReader().firstChunk(head)
            #expect(read == FirstChunk.of(head), "\(row.bytes)")
            #expect(read.kind == row.kind, "\(row.bytes)")
        }
    }

    @Test func `the mode in force when a callback comes gives its step, and none allows the rest`() {
        let chunk = DataModeCountsTests.hello
        let directions: [(DataCallback, DataDirection)] = [(.inbound, .inbound), (.outbound, .outbound)]
        for mode in DataMode.allCases {
            for scope in DataScope.allCases {
                for (callback, direction) in directions {
                    let callbacks = DataCallbackHarness()
                    let inForce = ModeInForce(mode: mode, scope: scope)
                    callbacks.recordNewFlow(DataModeCountsTests.labFlow(Self.key), watched: .both(.kib256))
                    let step = callbacks.record(callback, key: Self.key, chunk: chunk, mode: inForce)
                    let wanted = inForce.step(direction, port: .lab, transport: .tcp)
                    #expect(step == wanted, "\(mode) \(scope) \(callback)")
                    #expect(callbacks.modeNow() == (mode == .off ? .off : inForce), "\(mode) \(scope)")
                    let after = callbacks.record(callback, key: Self.key, chunk: chunk, mode: nil)
                    #expect(after == .allowRest(reporting: .never), "\(mode) \(scope) \(callback)")
                    #expect(callbacks.modeNow() == .off)
                    #expect(callbacks.reads == 0, "\(mode) \(scope) \(callback)")
                }
            }
        }
    }

    @Test func `the complete callbacks count no byte, read nothing and allow the rest, a first chunk still to come`() {
        let callbacks = DataCallbackHarness()
        callbacks.recordNewFlow(DataModeCountsTests.tlsFlow(Self.key), watched: .firstOutboundChunk(.kib16))
        for callback in [DataCallback.outboundComplete, .inboundComplete] {
            let step = callbacks.record(callback, key: Self.key, chunk: Data(), mode: DataModeCountsTests.first)
            #expect(step == .allowRest(reporting: .never))
        }
        #expect(callbacks.reads == 0)
        let state = callbacks.state
        #expect(state.dataCallbacks == 2)
        #expect(state.data.outboundCompleteCalls == 1)
        #expect(state.data.inboundCompleteCalls == 1)
        #expect(state.data.outboundBytes == 0 && state.data.inboundBytes == 0)
        #expect(state.firstChunks.counts(.safari).firstChunks == 0)
    }
}
