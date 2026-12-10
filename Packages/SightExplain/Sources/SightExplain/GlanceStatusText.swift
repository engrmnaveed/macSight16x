// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals

/// The words at the top of Glance and the menu bar item's spoken label, in M1: vitals only, nothing to decide.
///
/// From the copy guide's status sentences (§4) and its demo mode note (§5), and the A5 frame. The app wraps the two
/// lines in Glance's `GlanceStatus`. Busy, held and the other sentences name an actor, so they come with M2 and M3.
public enum GlanceStatusText {
    /// The status sentence while Sight shows vitals only (copy guide §4, First run; A5).
    public static let sentence = String(
        localized: "Vitals are live.",
        comment: "Glance's status sentence while Sight shows vitals only (A5)."
    )

    /// The second line while the Mac has no network path (copy guide §4, Offline; F1).
    public static let offline = String(
        localized: "This Mac is offline.",
        comment: "Second line under Glance's status sentence while the Mac has no network path (F1)."
    )

    /// The second line under the sentence: offline only when connectivity reads not connected, otherwise none.
    ///
    /// `nil` stands for no current reading (not read yet, a failed read, no network source), and claims nothing. A
    /// path that needs a connection set up, as a VPN that starts on demand, is not offline: a connection may still
    /// be made.
    public static func detail(connectivity: NetworkConnectivity?) -> String? {
        connectivity == .notConnected ? offline : nil
    }

    /// What VoiceOver reads for the menu bar item: the product, then vitals only (A5) or demo mode (copy guide §5).
    ///
    /// It names no value: the meter's rows are not read aloud in M1, and a row with no value is drawn unlit.
    public static func statusItemLabel(isDemo: Bool) -> String {
        isDemo ? demoModeLabel : vitalsOnlyLabel
    }

    private static let vitalsOnlyLabel = String(
        localized: "\(SightProduct.name), vitals only",
        comment: "VoiceOver label of the menu bar item, vitals only (A5). The argument is the product name."
    )

    private static let demoModeLabel = String(
        localized: "\(SightProduct.name), demo mode",
        comment: "VoiceOver label of the menu bar item in demo mode. The argument is the product name."
    )
}
