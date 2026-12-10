// SPDX-License-Identifier: Apache-2.0

/// Chooses between a sentence's singular and plural key by a count, as US English does: the singular for exactly 1,
/// the plural for any other count.
///
/// The one place a plural form is chosen (ruling L6 on M2-10). The count picks the key, and the number shown is the
/// formatter's text, so "1,450" is never chosen by its digits. M1-22's String Catalog replaces this helper with its
/// plural variations, which follow each language's own rules.
enum Plural {
    /// The key for `count`: `one` for exactly 1, otherwise `other`.
    static func key(for count: Int, one: SentenceKey, other: SentenceKey) -> SentenceKey {
        count == 1 ? one : other
    }
}
