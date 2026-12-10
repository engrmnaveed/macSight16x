// SPDX-License-Identifier: Apache-2.0

import SightUI

/// What one image of the meter is drawn from: the picture, and whether unlit cells take Increase Contrast's opacity.
///
/// The bar's appearance is not part of it: the image is a template, and the menu bar gives it its color.
public struct MeterImageKey: Sendable, Hashable {
    /// The cells to light.
    public let picture: MeterPicture

    /// Whether Increase Contrast is on.
    public let increasedContrast: Bool

    /// Makes a key.
    public init(picture: MeterPicture, increasedContrast: Bool) {
        self.picture = picture
        self.increasedContrast = increasedContrast
    }
}

/// Where the meter is shown: in the app, the menu bar's status item, and nothing else touches it.
///
/// Every update of a status item costs a full redraw by the system, whatever changed (spike S5 §5), so
/// `MeterPresenter` calls `show(_:accessibilityLabel:)` only when the picture, Increase Contrast or the label changed.
@MainActor
public protocol MeterDisplay: AnyObject {
    /// The image type the display shows, such as a template image.
    associatedtype Image

    /// Makes the image for a key, drawn with `MeterGlyph`. Called once per key while the presenter keeps the image.
    func makeImage(for key: MeterImageKey) -> Image

    /// Shows an image, with the label VoiceOver reads for it, in one change.
    func show(_ image: Image, accessibilityLabel: String)
}
