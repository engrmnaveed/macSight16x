// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The three buttons of the design system (00 Foundations): ink-filled for the one prominent action, plain, and
/// quiet. Accent is never a button color.
public struct SightButtonStyle: ButtonStyle {
    /// Which of the three.
    public enum Kind: Sendable {
        /// Ink-filled, `surface-1` text. At most one per region.
        case prominent
        /// `surface-1` with a `line-strong` border.
        case plain
        /// No fill or border until hovered.
        case quiet
        /// A quiet button that holds one glyph, square at the least click target (A7: the rows' chevrons).
        case quietGlyph
    }

    private let kind: Kind

    /// Makes a style.
    public init(_ kind: Kind) {
        self.kind = kind
    }

    public func makeBody(configuration: Configuration) -> some View {
        SightButtonBody(kind: kind, configuration: configuration)
    }
}

public extension ButtonStyle where Self == SightButtonStyle {
    /// The ink-filled prominent button.
    static var sightProminent: SightButtonStyle {
        SightButtonStyle(.prominent)
    }

    /// The plain button.
    static var sightPlain: SightButtonStyle {
        SightButtonStyle(.plain)
    }

    /// The quiet button.
    static var sightQuiet: SightButtonStyle {
        SightButtonStyle(.quiet)
    }

    /// The quiet button that holds one glyph.
    static var sightQuietGlyph: SightButtonStyle {
        SightButtonStyle(.quietGlyph)
    }
}

private struct SightButtonBody: View {
    let kind: SightButtonStyle.Kind
    let configuration: ButtonStyleConfiguration

    @State private var isHovered = false
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.sightIncreasedContrast) private var contrastOverride
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SightRadius.radiusMd, style: .continuous)
        configuration.label
            .sightType(.control)
            .lineLimit(1)
            .foregroundStyle(kind == .prominent ? SightColor.surface1 : SightColor.ink)
            .padding(.horizontal, kind == .quietGlyph ? 0 : SightSpacing.space3)
            .frame(width: kind == .quietGlyph ? SightSize.sizeHit : nil)
            .frame(minWidth: SightSize.sizeHit, minHeight: SightSize.sizeHit)
            .background(fill, in: shape)
            .overlay(shape.strokeBorder(border, lineWidth: HairlineDivider.width))
            .contentShape(shape)
            .onHover { isHovered = $0 }
    }

    private var isLit: Bool {
        isEnabled && (isHovered || configuration.isPressed)
    }

    private var fill: Color {
        switch kind {
        case .prominent: isLit ? SightColor.ink2 : SightColor.ink
        case .plain: isLit ? SightColor.surface3 : SightColor.surface1
        case .quiet, .quietGlyph: isLit ? SightColor.surface3 : .clear
        }
    }

    private var border: Color {
        switch kind {
        case .prominent: isLit ? SightColor.ink2 : SightColor.ink
        case .plain: SightColor.lineStrong
        // Increase Contrast gives quiet buttons an outline (tokens.json `increaseContrast.rules`).
        case .quiet, .quietGlyph:
            increasedContrast(contrastOverride, system: contrast) ? SightColor.lineStrong : .clear
        }
    }
}
