// SPDX-License-Identifier: Apache-2.0

/// The status sentence at the top of Glance, and its short second line (copy guide §4).
///
/// Only the states vitals can show are here. Held, stopped, paused and the others arrive with the controls (M3).
public struct GlanceStatus: Sendable, Codable, Hashable {
    /// What the sentence says.
    public enum Sentence: Sendable, Codable, Hashable {
        /// Network visibility is not on yet: "Vitals are live." (A5)
        case firstRun
        /// Nothing needs the person: "All quiet.", with how many agents are working, if any (A3).
        case calm(agentsWorking: Int)
    }

    /// What the sentence says.
    public let sentence: Sentence

    /// Whether this Mac has no connection. It is said once, as the second line (F1).
    public let isOffline: Bool

    /// Makes a status.
    public init(_ sentence: Sentence, isOffline: Bool = false) {
        self.sentence = sentence
        self.isOffline = isOffline
    }

    /// The sentence, in `heading`.
    public var title: String {
        switch sentence {
        case .firstRun: GlanceText.vitalsAreLive
        case .calm: GlanceText.allQuiet
        }
    }

    /// The second line, in `caption`, or `nil` for none. Being offline is said in place of the agents.
    public var detail: String? {
        if isOffline {
            return GlanceText.offline
        }
        switch sentence {
        case .firstRun:
            return nil
        case let .calm(agentsWorking):
            return agentsWorking > 0 ? GlanceText.agentsWorking(agentsWorking) : nil
        }
    }
}
