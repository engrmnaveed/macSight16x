// SPDX-License-Identifier: Apache-2.0

/// The Punycode encoder of RFC 3492, written from the RFC's prose and pseudocode. There is no decoder.
///
/// Sight uses it once, while reading the public suffix list, to turn the list's Unicode labels into the ASCII form
/// observed host names arrive in. It never sees observed text.
///
/// The RFC's one-letter names are spelled out: `n` is `nextCodePoint`, `h` is `handled`, `b` is `basic`, `m` is
/// `smallest`, `q` is `remainder`, `k` is `position` and `t` is `threshold`.
enum Punycode {
    // RFC 3492 §5, "Parameter values for Punycode".
    static let base: UInt32 = 36
    static let tMin: UInt32 = 1
    static let tMax: UInt32 = 26
    static let skew: UInt32 = 38
    static let damp: UInt32 = 700
    static let initialBias: UInt32 = 72
    static let initialN: UInt32 = 0x80
    static let delimiter = UInt8(ascii: "-")

    /// Encodes a sequence of code points (RFC 3492 §6.3), giving ASCII bytes with lower-case letters.
    ///
    /// Returns `nil` if a step overflows (§6.4) or the output would pass `maximumBytes`. Stopping at the limit bounds
    /// the work: each pass of the outer loop writes at least one byte.
    static func encode(_ input: [UInt32], maximumBytes: Int) -> [UInt8]? {
        // §6.4: the input's length must be representable, as the procedure assumes.
        guard let length = UInt32(exactly: input.count) else { return nil }
        var state = State(maximumBytes: maximumBytes)
        // "let h = b = the number of basic code points in the input; copy them to the output in order, followed by a
        // delimiter if b > 0". The check for a non-basic code point below n is left out, as §6.3 allows for
        // Punycode: every code point below initial_n is basic.
        for code in input where code < initialN {
            state.output.append(UInt8(code))
        }
        state.basic = UInt32(state.output.count)
        state.handled = state.basic
        if state.basic > 0 {
            state.output.append(delimiter)
        }
        guard state.output.count <= maximumBytes else { return nil }
        while state.handled < length {
            guard state.encodeNextCodePoint(of: input) else { return nil }
        }
        return state.output
    }

    /// What the procedure of §6.3 keeps from one pass to the next.
    private struct State {
        let maximumBytes: Int
        var output: [UInt8] = []
        var nextCodePoint = Punycode.initialN
        var delta: UInt32 = 0
        var bias = Punycode.initialBias
        var basic: UInt32 = 0
        var handled: UInt32 = 0

        init(maximumBytes: Int) {
            self.maximumBytes = maximumBytes
        }

        /// One pass of the outer loop: every place of the smallest code point not yet handled. Returns `false` on
        /// overflow or when the output would pass its limit.
        mutating func encodeNextCodePoint(of input: [UInt32]) -> Bool {
            // "let m = the minimum {non-basic} code point >= n in the input"
            var smallest = UInt32.max
            for code in input where code >= nextCodePoint && code < smallest {
                smallest = code
            }
            // "let delta = delta + (m - n) * (h + 1), fail on overflow"
            let (step, stepOverflow) = (smallest - nextCodePoint).multipliedReportingOverflow(by: handled + 1)
            let (added, addOverflow) = delta.addingReportingOverflow(step)
            guard !stepOverflow, !addOverflow else { return false }
            delta = added
            nextCodePoint = smallest
            for code in input {
                // "if c < n {or c is basic} then increment delta, fail on overflow"
                if code < nextCodePoint {
                    let (counted, countOverflow) = delta.addingReportingOverflow(1)
                    guard !countOverflow else { return false }
                    delta = counted
                }
                if code == nextCodePoint {
                    guard appendNumber(delta) else { return false }
                    bias = Punycode.adapt(delta, points: handled + 1, isFirst: handled == basic)
                    delta = 0
                    handled += 1
                }
            }
            // "increment delta and n". §6.3: delta cannot overflow here, for it is below the input's length, but it
            // is checked anyway; n could, but only once every code point is handled and the procedure is finished.
            let (nextDelta, deltaOverflow) = delta.addingReportingOverflow(1)
            guard !deltaOverflow else { return false }
            delta = nextDelta
            let (next, nextOverflow) = nextCodePoint.addingReportingOverflow(1)
            nextCodePoint = next
            return !nextOverflow || Int(handled) == input.count
        }

        /// Writes `delta` as a generalized variable-length integer (§3.3), the inner loop of §6.3. Returns `false` if
        /// the output would pass its limit.
        mutating func appendNumber(_ delta: UInt32) -> Bool {
            var remainder = delta
            var position = Punycode.base
            while true {
                // "let t = tmin if k <= bias {+ tmin}, or tmax if k >= bias + tmax, or k - bias otherwise". The
                // "+ tmin" is left out, as §6.3 says it can always be.
                let threshold = position <= bias
                    ? Punycode.tMin
                    : (position >= bias + Punycode.tMax ? Punycode.tMax : position - bias)
                if remainder < threshold {
                    break
                }
                output.append(Punycode.digit(threshold + (remainder - threshold) % (Punycode.base - threshold)))
                remainder = (remainder - threshold) / (Punycode.base - threshold)
                position += Punycode.base
                guard output.count < maximumBytes else { return false }
            }
            output.append(Punycode.digit(remainder))
            return output.count <= maximumBytes
        }
    }

    /// The bias adaptation function of RFC 3492 §6.1.
    static func adapt(_ delta: UInt32, points: UInt32, isFirst: Bool) -> UInt32 {
        var delta = isFirst ? delta / damp : delta / 2
        delta += delta / points
        var position: UInt32 = 0
        while delta > ((base - tMin) * tMax) / 2 {
            delta /= base - tMin
            position += base
        }
        return position + ((base - tMin + 1) * delta) / (delta + skew)
    }

    /// The code point for a digit value (RFC 3492 §5): 0 to 25 are `a` to `z`, 26 to 35 are `0` to `9`. Lower case,
    /// as §5 allows an encoder to choose.
    static func digit(_ value: UInt32) -> UInt8 {
        value < 26 ? UInt8(ascii: "a") + UInt8(value) : UInt8(ascii: "0") + UInt8(value - 26)
    }
}
