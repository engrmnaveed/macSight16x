// SPDX-License-Identifier: Apache-2.0

@testable import SightCapture
import Testing

/// What the reader asks of its source to pass over a block. A file may be all blocks of twelve bytes, so a buffer
/// filled for each of them is most of what reading it costs. This holds the calls, which are the same on every
/// machine; how long they take only the opt-in cost test shows (`PcapngCostTests`).
struct PcapngSkippingTests {
    @Test(arguments: [0, 4, 4000])
    func `a skipped block is three numbers and one step, with no bytes read into a buffer`(body: Int) throws {
        let count = 100
        let block = Raw.block(0x0000_0005, [UInt8](repeating: 1, count: body))
        let bytes = Raw.headerAndInterface + (0 ..< count).flatMap { _ in block }
        let calls = SourceCalls()
        let source = CountedSource(inner: MemorySource(bytes: bytes), calls: calls)
        var reader = PcapngReader(source: source, keepingBodiesOf: [])
        _ = try reader.next()
        _ = try reader.next()
        let before = (calls.reads, calls.words, calls.skips)
        while try reader.next() != nil {}
        #expect(reader.report.skipped.total == count)
        #expect(calls.reads == before.0)
        #expect(calls.words == before.1 + 3 * count)
        #expect(calls.skips == before.2 + count)
    }
}

/// How often a counted source was asked for something.
///
/// `@unchecked Sendable` is safe here because the one source that holds it is used by the one thread of its test.
final class SourceCalls: @unchecked Sendable {
    fileprivate(set) var reads = 0
    fileprivate(set) var words = 0
    fileprivate(set) var skips = 0
}

/// A source that counts the reader's calls and passes them on.
struct CountedSource: ByteSource {
    private var inner: MemorySource
    private let calls: SourceCalls

    init(inner: MemorySource, calls: SourceCalls) {
        self.inner = inner
        self.calls = calls
    }

    var remaining: Int {
        inner.remaining
    }

    var position: Int {
        inner.position
    }

    mutating func read(_ count: Int, appendingTo buffer: inout [UInt8]) throws(PcapngReadError) {
        calls.reads += 1
        try inner.read(count, appendingTo: &buffer)
    }

    mutating func readWord() throws(PcapngReadError) -> UInt32 {
        calls.words += 1
        return try inner.readWord()
    }

    mutating func skip(_ count: Int) throws(PcapngReadError) {
        calls.skips += 1
        try inner.skip(count)
    }

    mutating func clear(from offset: Int, count: Int?) {
        inner.clear(from: offset, count: count)
    }

    mutating func clearAll() {
        inner.clearAll()
    }
}
