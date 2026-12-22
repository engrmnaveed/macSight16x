// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

extension ObservedString {
    /// Observed text as it was stored, with its mark if it was cut, or `nil` if it cannot be made again.
    /// `ObservedString` only takes the mark through its coding, so marked text goes through JSON made by
    /// `JSONSerialization`, which escapes it.
    static func stored(_ text: String, truncated: Bool) -> ObservedString? {
        guard truncated else { return ObservedString(text) }
        guard let data = try? JSONSerialization.data(withJSONObject: ["text": text, "truncated": true]) else {
            return nil
        }
        return try? JSONDecoder().decode(ObservedString.self, from: data)
    }
}
