// SPDX-License-Identifier: Apache-2.0

extension SentenceName {
    /// The name between the markers that say where it stands, for a cell where it stands alone, such as a row's project
    /// (the lead's ruling F5 on the review): the plain reading, which VoiceOver hears, always puts it in the package's
    /// quotation marks, so that a project of one word named like one of Sight's words ("Held", "Idle") never reads as
    /// that word beside the row's other cells; the styled reading quotes it as `placed(_:bracketed:)` does. `nil` when
    /// nothing readable is left.
    func placedAlone(_ slot: NameSpan.Slot) -> String? {
        guard let shown else { return nil }
        let start = NameMarker.Start(
            slot: slot,
            origin: isObserved ? .observed : .dataFile,
            isQuotedInStyledText: isQuoted,
            isQuotedInPlainText: true
        )
        return String(start.scalar) + shown + String(NameMarker.end)
    }
}
