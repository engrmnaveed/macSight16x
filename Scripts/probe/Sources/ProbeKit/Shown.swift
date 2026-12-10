// SPDX-License-Identifier: Apache-2.0

/// Observed text as it will be shown: cut to a limit, and not yet escaped for either output.
public struct Shown: Sendable, Equatable {
    /// The text, at most `limit` characters. Untrusted: it is escaped when it is printed.
    public let text: String
    /// Whether the observed text was longer than the limit and was cut.
    public let isCut: Bool
    /// The most characters (Unicode code points) that were kept.
    public let limit: Int

    /// Keeps at most `limit` characters of the text.
    init(_ text: String, limit: Int) {
        var kept = String.UnicodeScalarView()
        var count = 0
        var isCut = false
        for scalar in text.unicodeScalars {
            if count == limit {
                isCut = true
                break
            }
            kept.append(scalar)
            count += 1
        }
        self.text = String(kept)
        self.isCut = isCut
        self.limit = limit
    }
}
