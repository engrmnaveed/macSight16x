// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The fixed words of the disk dropdown (A7d), in US English, the base localization, from the frame and
/// `docs/design/copy-guide.md` §5 and §7. A figure stands beside a fixed label, so nothing here says what is
/// happening. The words the copy guide lacks are proposed in `docs/engineering/views.md` §6.8, never added to the
/// guide by a builder. A volume's name is never one of these: it is observed text.
enum DiskDropdownText {
    static let disk = String(localized: "Disk", bundle: .module, comment: "Name of the disk dropdown (A7d).")
    static let read = String(
        localized: "Read",
        bundle: .module,
        comment: "The drives' reading, the chart's first line and its legend key (A7d). A rate follows."
    )
    static let write = String(
        localized: "Write",
        bundle: .module,
        comment: "The drives' writing, the chart's second line and its legend key (A7d). A rate follows."
    )
    static let external = String(
        localized: "external",
        bundle: .module,
        comment: "Beside the name of a volume that is not inside the Mac (A7d)."
    )
    static let volumes = String(
        localized: "Volumes",
        bundle: .module,
        comment: "VoiceOver: the list of volumes when it has no volume to show, before its state (A7d)."
    )

    /// A volume's free space beside its size: "412 GB free of 994 GB". The arguments are formatted sizes, either of
    /// which may be an em dash or its words for a figure that cannot be right.
    static func freeOf(_ free: String, _ total: String) -> String {
        String(
            localized: "\(free) free of \(total)",
            bundle: .module,
            comment: "A volume's free space and its size (A7d). Formatted sizes; either may be an em dash or its words."
        )
    }

    /// A volume's free space alone, while its size is not reported: "80 GB free". The argument is a formatted size,
    /// which may be an em dash or its words for a figure that cannot be right.
    static func free(_ free: String) -> String {
        String(
            localized: "\(free) free",
            bundle: .module,
            comment: "A volume's free space when its size is not reported (A7d). A formatted size; may be an em dash."
        )
    }

    /// The header's second line, the startup volume's size under its free space: "free of 994 GB". The argument is a
    /// formatted size.
    static func freeOfTotal(_ total: String) -> String {
        String(
            localized: "free of \(total)",
            bundle: .module,
            comment: "The disk dropdown's second line, under the startup volume's free space (A7d). A formatted size."
        )
    }
}
