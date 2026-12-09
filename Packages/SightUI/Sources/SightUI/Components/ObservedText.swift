// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SwiftUI

/// Observed text on screen, as plain text: `ObservedString.displayText`, never interpreted as markup or a format.
/// A name with nothing readable left reads "No readable name" (copy guide §5).
public struct ObservedText: View {
    private let text: ObservedString

    /// Shows observed text.
    public init(_ text: ObservedString) {
        self.text = text
    }

    public var body: some View {
        Text(verbatim: Self.shown(text))
    }

    /// The words drawn for observed text. A pure function of the text, so callable from any context.
    nonisolated static func shown(_ text: ObservedString) -> String {
        text.displayText ?? unreadable
    }

    /// What a name with nothing readable left reads.
    nonisolated static let unreadable = String(
        localized: "No readable name",
        bundle: .module,
        comment: "Shown in place of a name read from the system that has nothing readable left in it."
    )
}
