// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals

/// The words at the top of Glance, in M1 (vitals only, nothing to decide), and the menu bar item's spoken label.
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

    /// What VoiceOver reads for the menu bar item where nothing counts agents: the product, then vitals only (A5) or
    /// demo mode (copy guide §5).
    ///
    /// `readsConnections` is whether the build has a source of connections, by looking or with a filter. With one,
    /// "vitals only" is not true any more, so the label is the product's name alone (the lead's ruling (d) on a sampled
    /// day's header, M2-14).
    ///
    /// It names no value: the meter's vitals are not read aloud, and a row with no value is drawn unlit.
    public static func statusItemLabel(isDemo: Bool, readsConnections: Bool = false) -> String {
        switch (isDemo, readsConnections) {
        case (true, _): demoModeLabel
        case (false, true): SightProduct.name
        case (false, false): vitalsOnlyLabel
        }
    }

    /// What VoiceOver reads for the menu bar item where something counts the agents and bots that run now: the
    /// product, "demo mode" in demo mode, and how many run, every one of them, where the meter's row has four cells
    /// at most. `nil` stands for nothing that counts them: the label is then the one without a count.
    ///
    /// Not knowing is said, since the row is unlit then as it is for none. None is "no agents found": Sight knows the
    /// agents it recognizes, and another may be running.
    public static func statusItemLabel(
        isDemo: Bool,
        readsConnections: Bool = false,
        running: Observed<RunningAgents>?,
        formatter: SightFormatter
    ) -> String {
        guard let running else { return statusItemLabel(isDemo: isDemo, readsConnections: readsConnections) }
        let item = isDemo ? demoModeLabel : SightProduct.name
        guard case let .known(running) = running else { return StatusItemKey.cannotTell.text(item) }
        let agents = counted(running.agents, one: StatusItemKey.agent, other: .agents, formatter)
        let bots = counted(running.bots, one: ActiveRunKey.bot, other: .bots, formatter)
        return switch (agents, bots) {
        case let (agents?, bots?): StatusItemKey.running.text(item, JoinPhrase.twoNames.text(agents, bots))
        case let (count?, nil), let (nil, count?): StatusItemKey.running.text(item, count)
        case (nil, nil): StatusItemKey.noneFound.text(item)
        }
    }

    /// "1 agent" or "2 agents", or `nil` for none.
    private static func counted<Key: WordsKey>(
        _ number: Int,
        one: Key,
        other: Key,
        _ formatter: SightFormatter
    ) -> String? {
        number == 0 ? nil : Plural.key(for: number, one: one, other: other).text(formatter.count(number))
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
