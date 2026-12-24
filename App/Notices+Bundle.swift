// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightUI

extension Notices {
    /// The notices this copy of the app carries, or `nil` when it lacks either file (M6-18; docs/engineering/views.md
    /// §17.6).
    static var ofTheApp: Notices? {
        Notices { file in
            Bundle.main.url(forResource: file.rawValue, withExtension: nil)
                .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        }
    }
}
