// SPDX-License-Identifier: Apache-2.0

/// Reads a list of pids from a call shaped like `proc_listpids`: asked with no buffer, it says how many bytes the
/// list takes now; asked with a buffer, it fills it and says how many bytes it wrote, or a negative number on error.
///
/// The list can grow between the two calls, so the buffer has room for `headroom` more pids than the first answer.
/// A list that fills the buffer may have been cut short, so it is asked again with twice the room, up to `attempts`
/// times in all; a list that is still full after that is not read.
enum ProcessIDList {
    static let headroom = 64
    static let attempts = 3

    static func read(_ call: (UnsafeMutableRawBufferPointer?) -> Int32) -> [Int32]? {
        let estimate = call(nil)
        guard estimate > 0 else { return nil }
        var capacity = Int(estimate) / MemoryLayout<Int32>.stride + headroom
        for _ in 0 ..< attempts {
            var pids = [Int32](repeating: 0, count: capacity)
            let bytes = pids.withUnsafeMutableBytes { call($0) }
            guard bytes >= 0 else { return nil }
            let count = min(Int(bytes) / MemoryLayout<Int32>.stride, capacity)
            if count < capacity {
                return Array(pids.prefix(count))
            }
            capacity *= 2
        }
        return nil
    }
}
