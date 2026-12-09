// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// Observed text on screen, as plain text: `ObservedString.displayText`, never interpreted as markup or a format.
public struct ObservedText: View {
    private let text: ObservedString

    /// Shows observed text.
    public init(_ text: ObservedString) {
        self.text = text
    }

    public var body: some View {
        Text(verbatim: text.displayText)
    }
}
