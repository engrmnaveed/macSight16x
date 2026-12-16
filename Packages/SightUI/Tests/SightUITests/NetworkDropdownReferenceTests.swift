// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
@testable import SightUI
import SwiftUI
import Testing

/// The network dropdown against reference images, in light and dark, drawn whole at 2×, with its back button and its
/// footer as Glance will show it: the content's 348 pt, which is Glance's 360 less its 6 pt rim, as the references of
/// A7a and A7b are. This guards against change only: a person compared each reference with its frame (A7c) when it
/// was recorded. See `ReferenceImages`.
///
/// `dropdown-network` is A7c as the rulings leave it: the rates, the chart of the last hour, the private address and
/// the one sentence. `dropdown-network-states` is offline, with one rate inside a gap, one that cannot be right, and
/// the address not read yet.
@MainActor
struct NetworkDropdownReferenceTests {
    /// The views, by reference name, drawn whole: a region that scrolls does not render into an image.
    static func render(_ name: String, scheme: ColorScheme) throws -> CGImage {
        let view = switch name {
        case "dropdown-network": AnyView(NetworkDropdownPreviewContent.network())
        case "dropdown-network-states": AnyView(NetworkDropdownPreviewContent.states())
        default: throw UnknownView(name: name)
        }
        return try ReferenceImages.render(view.environment(\.dropdownHeightLimit, .infinity), scheme: scheme)
    }

    /// A reference name no view is drawn for.
    private struct UnknownView: Error {
        let name: String
    }

    @Test(
        .enabled(if: ReferenceImages.runs, Comment(rawValue: ReferenceImages.skipReason)),
        arguments: ["dropdown-network", "dropdown-network-states"], [ColorScheme.light, .dark]
    )
    func `the view still draws its reference`(name: String, scheme: ColorScheme) throws {
        try ReferenceImages.check(name, image: Self.render(name, scheme: scheme), scheme: scheme)
    }

    /// The reference is the whole dropdown: 348 wide and 288 tall at 2×, with something drawn in it.
    @Test(arguments: ["dropdown-network", "dropdown-network-states"])
    func `the reference is the whole dropdown`(name: String) throws {
        let image = try Self.render(name, scheme: .light)
        #expect(image.width == 696)
        #expect(image.height == 576)
        #expect(try !#require(Pixels(image)).isUniform, "nothing was drawn")
    }
}
