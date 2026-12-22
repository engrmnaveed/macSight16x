// SPDX-License-Identifier: Apache-2.0

/// The connection inspector's facts in words, by the frame's headings (B10): Who, Where and How much, the sections
/// that need no capture. How, Packets and Decision are M4-06's.
///
/// A fact Sight does not have reads "Not known", never as empty and never as zero. A field that cannot apply is left
/// out: an app has no Session, a connection with no name no Name from, and one that was not held no Held for.
public struct InspectorFields: Sendable, Hashable {
    /// A heading, in the frame's order.
    public enum Section: Sendable, Hashable, CaseIterable {
        case who
        case place
        case amount

        /// The heading: "Who", "Where", "How much".
        public var title: String {
            switch self {
            case .who: InspectorLabelKey.who.text()
            case .place: InspectorLabelKey.place.text()
            case .amount: InspectorLabelKey.amount.text()
            }
        }
    }

    /// The facts of Who.
    public let who: [InspectorField]

    /// The facts of Where.
    public let place: [InspectorField]

    /// The facts of How much.
    public let amount: [InspectorField]

    init(_ wording: InspectorWording) {
        who = wording.who
        place = wording.place
        amount = wording.amount
    }

    /// The facts under a heading.
    public subscript(section: Section) -> [InspectorField] {
        switch section {
        case .who: who
        case .place: place
        case .amount: amount
        }
    }

    /// The last line of How much: "Sight shows who was talking and how much, never what was said."
    public static var closing: String {
        InspectorKey.closing.text()
    }
}
