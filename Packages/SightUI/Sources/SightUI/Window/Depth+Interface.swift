// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// What the depth dial shows of a depth (artboard 00, S1; screen-spec, shared rules): its glyph, the multiple, the
/// name VoiceOver reads and the help tag. The type is `SightCore`'s, which the sentences share.
public extension Depth {
    /// The number of cells in the dial's glyph: 1, 4 or 16. Each step splits every cell in four, and the 16× glyph is
    /// the mark (design system §7).
    var cells: Int {
        rawValue
    }

    /// The multiple as the dial shows it: "1×".
    var shown: String {
        switch self {
        case .glance: WindowText.glanceShown
        case .detail: WindowText.detailShown
        case .inspect: WindowText.inspectShown
        }
    }

    /// Its name, as VoiceOver reads the dial's segment: "Glance".
    var name: String {
        switch self {
        case .glance: WindowText.glance
        case .detail: WindowText.detail
        case .inspect: WindowText.inspect
        }
    }

    /// Its help tag (artboard 00): "Glance. Sentences."
    var help: String {
        switch self {
        case .glance: WindowText.glanceHelp
        case .detail: WindowText.detailHelp
        case .inspect: WindowText.inspectHelp
        }
    }
}

public extension EnvironmentValues {
    /// The depth the current section is seen at (architecture §7). The window sets it from its state; a view that
    /// shows more at 4× or 16× reads it. 1× unless set.
    @Entry var sightDepth: Depth = .glance
}
