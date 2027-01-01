// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import SwiftUI

/// What the window around Glance needs from the design (A3, A5): its width, its corners, how far under the menu bar
/// item it hangs, and the name VoiceOver gives it.
public enum GlanceWindow {
    /// Glance's width, rim included (`size-popover`).
    public static let width = SightSize.sizePopover

    /// The rim of glass around the solid content: 6 pt (`design-outcome.md` §3).
    public static let rim = GlanceLayout.rim

    /// The tallest Glance is, rim included: the popover's 640 pt (A4, A7). A dropdown taller than that scrolls between
    /// its header and its footer.
    public static let maximumHeight = DropdownLayout.maximumHeight

    /// The radius of Glance's outer corners (`radius-xl`).
    public static let cornerRadius = SightRadius.radiusXl

    /// The space between the bottom of the menu bar item and the top of Glance (A5).
    public static let gapBelowItem = GlanceLayout.gapBelowItem

    /// The name VoiceOver gives the panel (A5).
    public static let accessibilityLabel = GlanceText.panel
}

/// The chrome around Glance's content (A3, A5; design system §6): a 6 pt rim of the system's glass with `radius-xl`
/// corners, and inside it the solid content, clipped to 10 pt corners, with a 1 pt `line` around it.
///
/// Nothing a person reads sits on the glass. With Increase Contrast or Reduce Transparency the rim is opaque
/// `surface-0` with a 1 pt `line-strong` outline (tokens.json, `increaseContrast.rules`). The shadow is the window's
/// own: the panel that holds this view draws it. Nothing animates.
public struct GlanceChrome<Content: View>: View {
    private let content: Content

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.sightIncreasedContrast) private var contrastOverride
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.sightReducedTransparency) private var transparencyOverride

    /// Puts content inside the chrome. The content is drawn 348 pt wide, its own height.
    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        let outer = RoundedRectangle(cornerRadius: GlanceWindow.cornerRadius, style: .continuous)
        let inner = RoundedRectangle(cornerRadius: GlanceLayout.contentRadius, style: .continuous)
        // The line around the content: a shape one hairline larger on every side, behind it.
        let line = RoundedRectangle(
            cornerRadius: GlanceLayout.contentRadius + HairlineDivider.width,
            style: .continuous
        )
        content
            .modifier(PanelSubtitle())
            .frame(width: GlanceLayout.contentWidth)
            .clipShape(inner)
            .background {
                line.fill(SightColor.line)
                    .padding(-HairlineDivider.width)
                    .accessibilityHidden(true)
            }
            .frameProbe("chrome.content")
            .padding(GlanceLayout.rim)
            .frame(width: GlanceWindow.width)
            .background {
                rim(outer)
                    .accessibilityHidden(true)
            }
            .overlay {
                if isOpaque {
                    outer.strokeBorder(SightColor.lineStrong, lineWidth: HairlineDivider.width)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(outer)
            .frameProbe("chrome")
    }

    /// Whether the rim is drawn opaque: Increase Contrast or Reduce Transparency is on.
    private var isOpaque: Bool {
        increasedContrast(contrastOverride, system: contrast) || (transparencyOverride ?? reduceTransparency)
    }

    @ViewBuilder
    private func rim(_ shape: RoundedRectangle) -> some View {
        if isOpaque {
            shape.fill(SightColor.surface0)
        } else {
            Color.clear.glassEffect(.regular, in: shape)
        }
    }
}
