// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// The help pages, as one copy of Sight shows them (M6-04). The app draws them itself, and they need no network.
///
/// A sentence that is not true of the copy is not in it, and neither is a page with nothing to say. So there is no
/// way to ask for an empty page: `pages` is the list the window has, and `page(_:)` says that there is none, so that
/// whatever would lead to it is not drawn either.
///
/// The words are proposals for the copy guide, listed page by page in `docs/design/help-pages.md`. A sentence that
/// another part of Sight says too is that part's own, taken from there.
public struct HelpPages: Sendable, Hashable {
    /// The window's name, and that of the menus' lines that open it.
    public static let title = Words.title

    /// What VoiceOver calls the list of pages.
    public static let listName = Words.listName

    /// What stands over the list of pages.
    public let introduction: [String]

    /// The pages that have something to say, in their order.
    public let pages: [HelpPage]

    /// What stands under the list: who makes Sight.
    public let credit: String

    /// Makes the pages for a copy of Sight.
    public init(_ facts: HelpFacts, formatter: SightFormatter) {
        introduction = [Words.what, Words.noNetwork]
        pages = HelpPage.Subject.allCases.compactMap { HelpPage($0, facts, formatter) }
        credit = Words.credit
    }

    /// A page, or `nil` where this copy has nothing to say on it: then nothing should lead there.
    public func page(_ subject: HelpPage.Subject) -> HelpPage? {
        pages.first { $0.id == subject }
    }
}

/// One help page, with something on it.
public struct HelpPage: Sendable, Hashable, Identifiable {
    /// What a page is about, in the order listed.
    public enum Subject: Sendable, Hashable, CaseIterable {
        /// The menu bar, Glance and the window, part by part.
        case shows
        /// How to read the meter.
        case meter
        /// What Sight does not see (spike S7 §1).
        case limits
        /// What a program can do all the same (security-privacy §3).
        case programs
        /// What Sight asks of other computers.
        case leaves
        /// What is stored, where, and for how long.
        case keeps
        /// How to remove Sight.
        case removing
    }

    /// Which page it is.
    public let id: Subject

    /// Its title.
    public let title: String

    /// What it is about: the line under its title.
    public let summary: String

    /// What it says. Never empty.
    public let sections: [HelpSection]

    init?(_ subject: Subject, _ facts: HelpFacts, _ formatter: SightFormatter) {
        let sections = switch subject {
        case .shows: HelpShows.sections(facts, formatter)
        case .meter: HelpMeter.sections(facts, formatter)
        case .limits: HelpLimit.sections(facts, formatter)
        case .programs: HelpPrograms.sections(facts)
        case .leaves: HelpLeaves.sections(facts)
        case .keeps: HelpKeeps.sections(facts, formatter)
        case .removing: HelpRemoving.sections(facts)
        }
        guard !sections.isEmpty else { return nil }
        id = subject
        title = subject.title
        summary = subject.summary
        self.sections = sections
    }
}

public extension HelpPage.Subject {
    /// The page's title.
    var title: String {
        switch self {
        case .shows: Words.shows
        case .meter: Words.meter
        case .limits: Words.limits
        case .programs: Words.programs
        // The title of the same part of Settings.
        case .leaves: PrivacyAndDataText.whatLeaves
        case .keeps: Words.keeps
        case .removing: Words.removing
        }
    }

    /// What the page is about, for the line under its title. It is true of every copy of Sight.
    internal var summary: String {
        switch self {
        case .shows: Words.showsSummary
        case .meter: Words.meterSummary
        case .limits: Words.limitsSummary
        case .programs: Words.programsSummary
        case .leaves: Words.leavesSummary
        case .keeps: Words.keepsSummary
        case .removing: Words.removingSummary
        }
    }
}

/// A part of a help page. It always says something: a heading never stands alone.
public struct HelpSection: Sendable, Hashable {
    /// Its heading, or `nil` for what a page begins with.
    public let heading: String?

    /// What it says, from the top. Never empty.
    public let blocks: [HelpBlock]

    /// Makes a section of what there is to say, or none where that is nothing.
    init?(_ heading: String? = nil, _ blocks: [HelpBlock?]) {
        let said = blocks.compactMap(\.self)
        guard !said.isEmpty else { return nil }
        self.heading = heading
        self.blocks = said
    }
}

/// One thing in a help page.
public enum HelpBlock: Sendable, Hashable {
    /// One sentence or a few that belong together.
    case text(String)
    /// A name or a time, and what is to say of it. Rows that follow one another are one table.
    case row(name: String, text: String)
    /// A place on this Mac, as a person reads it, with "~" for the home folder. It is one of Sight's own names, never
    /// an observed one, and not for opening.
    case place(String)
    /// The button that opens the page the versions are downloaded from.
    case openDownloadPage

    /// A block that is there only where something is so.
    static func text(_ words: String, if isSo: Bool) -> HelpBlock? {
        isSo ? .text(words) : nil
    }
}

/// The words over and under the list, and each page's title with the line under it.
private enum Words {
    static let title = String(
        localized: "\(SightProduct.name) Help",
        comment: "Menu item that opens the help pages, and their window's name. The argument is the product name."
    )
    static let listName = String(localized: "Pages", comment: "Help: VoiceOver name of the list of pages at the side.")
    static let what = String(
        localized: "What Sight shows, what it can't, and what leaves this Mac.",
        comment: "Help: over the list of pages."
    )
    static let noNetwork = String(
        localized: "These pages are part of the app. Reading them needs no network.",
        comment: "Help: over the list of pages."
    )
    static let credit = String(
        localized: """
        \(SightProduct.name) is free and open source. It's made and maintained by Muhammad Naveed and affiliated with \
        16xBrains.
        """,
        comment: "Help: under the list of pages. The argument is the product name. The two names are not translated."
    )

    // MARK: Titles

    static let shows = String(
        localized: "What Sight shows",
        comment: "Help: title of the page about the parts of the app."
    )
    static let meter = String(
        localized: "Reading the meter",
        comment: "Help: title of the page about the small grid in the menu bar."
    )
    static let limits = String(
        localized: "What Sight can't see",
        comment: "Help: title of the page about what the app does not see."
    )
    static let programs = String(
        localized: "What a program can still do",
        comment: "Help: title of the page about what programs can do although the app looks at them."
    )
    static let keeps = String(
        localized: "What Sight keeps",
        comment: "Help: title of the page about what the app stores."
    )
    static let removing = String(
        localized: "Removing Sight",
        comment: "Help: title of the page about uninstalling the app."
    )

    // MARK: The lines under the titles

    static let showsSummary = String(
        localized: "The menu bar, Glance and the window, part by part.",
        comment: "Help: the line under the title “What Sight shows”."
    )
    static let meterSummary = String(
        localized: "What the rows and their cells mean.",
        comment: "Help: the line under the title “Reading the meter”."
    )
    static let limitsSummary = String(
        localized: "What a look at this Mac leaves out.",
        comment: "Help: the line under the title “What Sight can't see”."
    )
    static let programsSummary = String(
        localized: "Why seeing is not the same as stopping.",
        comment: "Help: the line under the title “What a program can still do”."
    )
    static let leavesSummary = String(
        localized: "What Sight asks of other computers, and what it never sends.",
        comment: "Help: the line under the title “What leaves this Mac”."
    )
    static let keepsSummary = String(
        localized: "What is stored, where, and for how long.",
        comment: "Help: the line under the title “What Sight keeps”."
    )
    static let removingSummary = String(
        localized: "What goes, what stays, and where it is.",
        comment: "Help: the line under the title “Removing Sight”."
    )
}
