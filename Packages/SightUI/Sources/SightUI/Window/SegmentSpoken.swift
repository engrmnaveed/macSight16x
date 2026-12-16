// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// What accessibility is given for one segment of `SightSegmentedControl`: its name, with its help tag as the hint
/// (`WindowSpoken.segment`); whether it is the chosen one; and whether it can be chosen.
///
/// The control reads this and composes nothing itself, so what a segment says is pinned by a test that calls
/// `segments(_:selection:name:help:isEnabled:)`. Where each element sits is not: SwiftUI builds no accessibility
/// tree in a unit test, so the frames are checked on screen (views.md §7.8, §13.8).
struct SegmentSpoken: Hashable {
    /// The segment's name, and its help tag as the hint when it has one.
    let element: SpokenElement
    /// Whether the segment is the chosen one: drawn selected, and given the selected trait.
    let isSelected: Bool
    /// Whether the segment can be chosen; one that cannot is drawn faded and is dimmed for VoiceOver.
    let isEnabled: Bool

    /// The traits added to the segment's button: selected when it is the chosen one.
    var traits: AccessibilityTraits {
        isSelected ? .isSelected : []
    }

    /// Each option's segment, in order, for the choice `selection`.
    static func segments<Value: Hashable>(
        _ options: [Value],
        selection: Value,
        name: (Value) -> String,
        help: (Value) -> String?,
        isEnabled: (Value) -> Bool
    ) -> [SegmentSpoken] {
        options.map { value in
            SegmentSpoken(
                element: WindowSpoken.segment(name(value), help: help(value)),
                isSelected: value == selection,
                isEnabled: isEnabled(value)
            )
        }
    }
}
