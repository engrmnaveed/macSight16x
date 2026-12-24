// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Keeps the last answer of the list of versions between two runs of the app, beside what the person chose in Settings.
///
/// Any program of the person's can write there. What is not an answer of the right shape reads as none, and what an
/// answer from the future may say is `UpdateModel`'s to decide.
@MainActor
public struct UpdateAnswerStore {
    /// The name the answer is kept under.
    public nonisolated static let key = "Updates.answer"

    private let storage: any SettingsStorage

    /// Makes the store over the place where the settings are kept.
    public init(storage: any SettingsStorage) {
        self.storage = storage
    }

    /// The answer that was kept, or `nil`.
    public func read() -> UpdateAnswer? {
        guard case let .text(text) = storage.setting(forKey: Self.key) else { return nil }
        return try? JSONDecoder().decode(UpdateAnswer.self, from: Data(text.utf8))
    }

    /// Keeps an answer in place of the last one.
    public func keep(_ answer: UpdateAnswer) {
        guard let data = try? JSONEncoder().encode(answer) else { return }
        storage.keep(String(bytes: data, encoding: .utf8).map { .text($0) }, forKey: Self.key)
    }
}
