// SPDX-License-Identifier: Apache-2.0

import Foundation

/// The word for how strong a signal is (`WordsKey` says how they are looked up). Never a number: numbers read as a
/// threat score (decision #6 b). Strong is a signal of 4 points or more, Medium 2 or 3, Light 1 (decision #50 f).
///
/// The three words are the copy guide's (§5, "Signal strength").
enum StrengthKey: WordsKey {
    /// "Strong".
    case strong
    /// "Medium".
    case medium
    /// "Light".
    case light

    /// The word for a strength.
    init(_ strength: DecisionSignal.Strength) {
        self = switch strength {
        case .strong: .strong
        case .medium: .medium
        case .light: .light
        }
    }

    func resource(_: String, _: String, _: String, _: String) -> LocalizedStringResource {
        let comment: StaticString = "How strong a signal is, beside its sentence. Never a number."
        return switch self {
        case .strong: LocalizedStringResource("Strong", comment: comment)
        case .medium: LocalizedStringResource("Medium", comment: comment)
        case .light: LocalizedStringResource("Light", comment: comment)
        }
    }
}
