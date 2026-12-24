// SPDX-License-Identifier: Apache-2.0

import SwiftUI

extension EnvironmentValues {
    /// Whether the Network page scrolls. It does in the app; previews and frame checks turn it off, since a region
    /// that scrolls draws nothing into an image (views.md §5.1).
    @Entry var networkPageScrolls = true

    /// How often the Network page asks for a newer one while it is shown: once a minute, as the other sections do.
    /// Only a test gives another time, so that it need not wait a minute to see the page ask.
    @Entry var networkRefreshInterval = Duration.seconds(60)
}

/// The Network section's content at 1× (B9, F4; views.md §15.5): the day's sentences over the destinations card, in the
/// content's insets and scrolling with the window, or the state F4 draws in their place. Before the feed's first page
/// it is the skeleton, in the columns of the card that the day will have.
///
/// It words nothing and reads no clock. What choosing "Show all" does is the caller's; with nothing to do the button is
/// not drawn. While it is given `onRefresh`, which the app passes only while Network can be seen, it asks for a newer
/// page once a minute, as Activity and Agents do. Nothing animates.
public struct NetworkPageView: View {
    private let page: NetworkPage?
    private let loading: NetworkCardKind?
    private let showAll: (() -> Void)?
    private let onRefresh: (@MainActor () -> Void)?

    @Environment(\.networkPageScrolls) private var scrolls
    @Environment(\.networkRefreshInterval) private var refreshInterval

    /// Makes the content.
    ///
    /// - Parameters:
    ///   - page: The feed's page, or `nil` before its first.
    ///   - loading: Which card the day will have, or `nil` where that is not known: the skeleton then has no columns.
    ///   - showAll: What choosing "Show all" does.
    ///   - onRefresh: What to call once a minute while the page is shown.
    public init(
        page: NetworkPage?,
        loading: NetworkCardKind? = nil,
        showAll: (() -> Void)? = nil,
        onRefresh: (@MainActor () -> Void)? = nil
    ) {
        self.page = page
        self.loading = loading
        self.showAll = showAll
        self.onRefresh = onRefresh
    }

    public var body: some View {
        state
            .task(id: onRefresh != nil) {
                guard let onRefresh else { return }
                await SystemRefresh.every(refreshInterval, perform: onRefresh)
            }
    }

    /// F4's state for the page, or the page itself.
    @ViewBuilder private var state: some View {
        switch page {
        case .none:
            NetworkSkeletonView(card: loading)
        case let .unavailable(words):
            NetworkUnavailableView(words: words)
        case let .empty(words):
            NetworkEmptyView(words: words)
        case let .list(list):
            if scrolls {
                ScrollView(.vertical) {
                    content(list)
                }
                .scrollBounceBehavior(.basedOnSize)
            } else {
                content(list)
            }
        }
    }

    private func content(_ list: NetworkList) -> some View {
        VStack(alignment: .leading, spacing: NetworkLayout.pageGap) {
            if list.isOffline {
                NetworkOfflineBanner()
            }
            if list.sentence != nil || !list.notes.isEmpty {
                NetworkSummaryView(list: list)
            }
            switch list.card {
            case let .byPlace(ledger):
                NetworkLedgerView(ledger, fold: list.fold, notListed: list.notListed, showAll: showAll)
            case let .byProgram(programs):
                NetworkProgramsView(programs, fold: list.fold, notListed: list.notListed, showAll: showAll)
            }
            if let covers = list.covers {
                NetworkCovers(scope: covers)
            }
            if let closing = list.closing {
                Text(verbatim: closing)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink3)
                    .frameProbe("closing")
            }
        }
        .padding(NetworkLayout.pageInsets)
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

/// The day in words over the card: B9's sentence in `heading` and `ink`, a heading for VoiceOver too, with what was
/// stopped after it on the same line; then a line for each thing it leaves out or may have missed, in `caption` and
/// `ink-2`. Everything wraps and nothing is cut.
struct NetworkSummaryView: View {
    let list: NetworkList

    var body: some View {
        VStack(alignment: .leading, spacing: NetworkLayout.summaryGap) {
            if let sentence = list.sentence {
                Text(verbatim: sentence)
                    .sightType(.heading)
                    .foregroundStyle(SightColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .frameProbe("summary.sentence")
            }
            NetworkNotes(notes: list.notes)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frameProbe("summary")
    }
}

/// The lines that say what the day's sentence leaves out or may have missed, one under another.
struct NetworkNotes: View {
    let notes: [String]
    /// Whether the lines are centred, as under F4's centred words, or at the leading edge, as over the card.
    var isCentered = false

    var body: some View {
        if !notes.isEmpty {
            VStack(alignment: isCentered ? .center : .leading, spacing: NetworkLayout.noteGap) {
                ForEach(notes.indices, id: \.self) { place in
                    Text(verbatim: notes[place])
                        .sightType(.caption)
                        .foregroundStyle(SightColor.ink2)
                        .multilineTextAlignment(isCentered ? .center : .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frameProbe("note.\(place)")
                }
            }
        }
    }
}

/// Whose processes the day's connections were read of, "Covers" and "Your processes" on one line, in the words and the
/// type the System section's list has for it (decision #33). One element for VoiceOver.
struct NetworkCovers: View {
    let scope: ProcessList.Scope

    var body: some View {
        let line = DropdownSpoken.covers(scope)
        HStack(spacing: SightSpacing.space2) {
            Text(verbatim: line.label)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink2)
            Text(verbatim: line.value)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink)
                .frameProbe("covers.value")
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .spoken(line)
        .frameProbe("covers")
    }
}

/// F4's Offline: one banner over the rest of the page, which stays as it is, in the words and the shape the other
/// sections have for it.
struct NetworkOfflineBanner: View {
    var body: some View {
        AgentsBanner(text: SystemText.offline)
            .frameProbe("offline")
    }
}
