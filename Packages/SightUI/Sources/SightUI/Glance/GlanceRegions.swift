// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The top of Glance (A3 §1, A5): the meter at 32 pt, the status sentence in `heading` with an optional second line
/// in `caption`, both as given, and an optional control on the right (the mode pill, M3). While the status is not known
/// yet two blocks stand in its place (F1, Loading).
public struct GlanceHeader<Accessory: View>: View {
    private let status: GlanceStatus?
    private let meter: MeterPicture
    private let accessory: Accessory

    /// Makes a header with a control on the right. A status of `nil` is not known yet.
    public init(status: GlanceStatus?, meter: MeterPicture, @ViewBuilder accessory: () -> Accessory) {
        self.status = status
        self.meter = meter
        self.accessory = accessory()
    }

    public var body: some View {
        HStack(spacing: SightSpacing.space3) {
            MeterView(meter, multiple: GlanceLayout.headerMeterMultiple)
                .frameProbe("header.meter")
            if let status {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: status.sentence)
                        .sightType(.heading)
                        .foregroundStyle(SightColor.ink)
                        .frameProbe("header.sentence")
                    if let detail = status.detail {
                        Text(verbatim: detail)
                            .sightType(.caption)
                            .foregroundStyle(SightColor.ink2)
                            .frameProbe("header.detail")
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                .frameProbe("header.status")
            } else {
                GlanceStatusSkeleton()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frameProbe("header.status")
            }
            accessory
        }
        .padding(.horizontal, SightSpacing.space3)
        .frame(height: GlanceLayout.headerHeight)
    }
}

public extension GlanceHeader where Accessory == EmptyView {
    /// Makes a header with nothing on the right, as in first run (A5).
    init(status: GlanceStatus?, meter: MeterPicture) {
        self.init(status: status, meter: meter) { EmptyView() }
    }
}

/// The block that offers network visibility in place of the actors, before it is on (A5).
public struct NetworkVisibilityCard: View {
    private let onTurnOn: @MainActor () -> Void

    /// Makes the block. `onTurnOn` starts turning network visibility on.
    public init(onTurnOn: @escaping @MainActor () -> Void) {
        self.onTurnOn = onTurnOn
    }

    public var body: some View {
        // The frame's 6 px gaps are off the spacing scale: 4 between the title and its explanation and 12 above the
        // button are the steps beside them, so the block is 122 pt, not the frame's 124 (views.md §6).
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: GlanceText.networkVisibilityTitle)
                .sightType(.bodyStrong)
                .foregroundStyle(SightColor.ink)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: GlanceText.networkVisibilityExplanation)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, SightSpacing.space1)
            Button(GlanceText.turnOn, action: onTurnOn)
                .buttonStyle(.sightProminent)
                .frameProbe("card.turnOn")
                .padding(.top, SightSpacing.space3)
        }
        .padding(.vertical, SightSpacing.space4)
        .padding(.horizontal, SightSpacing.space3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SightColor.surface1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(GlanceText.networkVisibilityRegion)
    }
}

/// The bottom of Glance (A3 §5): "Pause agents" on the left when agents can be paused (M3), "Open 16x Sight" on the
/// right once there is a window to open (M1-13). A control without its callback is not shown.
public struct GlanceFooter: View {
    private let onPauseAgents: (@MainActor () -> Void)?
    private let onOpenApp: (@MainActor () -> Void)?

    /// Makes a footer. Without `onPauseAgents` it has only "Open 16x Sight", as in first run (A5).
    public init(
        onPauseAgents: (@MainActor () -> Void)? = nil,
        onOpenApp: (@MainActor () -> Void)? = nil
    ) {
        self.onPauseAgents = onPauseAgents
        self.onOpenApp = onOpenApp
    }

    /// Whether a footer with these callbacks has a control to show. One with none is left out, line and all.
    public static func hasControl(
        onPauseAgents: (@MainActor () -> Void)?,
        onOpenApp: (@MainActor () -> Void)?
    ) -> Bool {
        onPauseAgents != nil || onOpenApp != nil
    }

    public var body: some View {
        HStack(spacing: SightSpacing.space2) {
            if let onPauseAgents {
                Button(GlanceText.pauseAgents, action: onPauseAgents)
                    .buttonStyle(.sightQuiet)
                    .frameProbe("footer.pauseAgents")
            }
            Spacer(minLength: 0)
            if let onOpenApp {
                Button(GlanceText.openApp, action: onOpenApp)
                    .buttonStyle(.sightPlain)
                    .frameProbe("footer.openApp")
            }
        }
        .padding(.horizontal, SightSpacing.space2)
        .frame(height: GlanceLayout.footerHeight)
    }
}
