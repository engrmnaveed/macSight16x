// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The timeline of a session (B7: "Session timeline"): the title with the span in words, a lane each for commands, data
/// and sensitive files, the axis, a line that says what the lanes' scales are, and where files are not watched a line
/// that says so in place of their lane.
///
/// Where everything goes comes from `SessionTimelineLayout`; the view draws it and computes nothing. It takes no
/// pointer: the frame's sentence under the pointer and its dragging are not built, so nothing here promises them.
struct SessionTimelineView: View {
    let timeline: AgentSessionTimeline
    /// How wide a lane is (`SessionLayout.laneWidth(content:)`).
    let laneWidth: CGFloat

    @Environment(\.sightFormatter) private var formatter

    var body: some View {
        let layout = SessionTimelineLayout(timeline, width: laneWidth, calendar: formatter.calendar)
        VStack(alignment: .leading, spacing: SessionLayout.timelineGap) {
            SessionCardTitle(title: SessionText.timeline, caption: timeline.caption)
                .frameProbe("timeline.title")
            VStack(alignment: .leading, spacing: SessionLayout.laneGap) {
                commands(layout)
                network(layout)
                files(layout)
                SessionAxisView(timeline: timeline, layout: layout)
                    .frame(width: laneWidth, height: SessionLayout.axisHeight, alignment: .topLeading)
                    .frameProbe("axis")
                    .padding(.leading, SessionLayout.laneLeading)
                if let scales = SessionSpoken.scales(layout, of: timeline, formatter: formatter) {
                    Text(verbatim: scales)
                        .sightType(.caption)
                        .foregroundStyle(SightColor.ink3)
                        .agentsWrapped()
                        .frameProbe("scales")
                        .padding(.leading, SessionLayout.laneLeading)
                }
            }
            if case let .notWatched(words) = timeline.files {
                SessionFilesLine(words: words)
                    .sessionElement(SessionSpoken.files(timeline, formatter: formatter))
            }
        }
        .padding(SessionLayout.timelinePadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .systemCard()
        .frameProbe("timeline")
        .accessibilityElement(children: .contain)
        .accessibilityLabel(SessionText.timelineCard)
    }

    // MARK: The lanes

    @ViewBuilder private func commands(_ layout: SessionTimelineLayout) -> some View {
        let height = SessionLayout.commandsHeight
        Group {
            switch timeline.commands {
            case let .seen(_, total):
                SessionLane(name: SessionText.commands, height: height, total: total, probe: "commands") {
                    SessionLinesView(lines: layout.commands.lines)
                        .frame(width: laneWidth, height: height)
                }
            case let .notWatched(words):
                SessionUnwatchedLane(name: SessionText.commands, height: height, words: words, probe: "commands")
            }
        }
        .sessionElement(SessionSpoken.commands(timeline.commands))
    }

    @ViewBuilder private func network(_ layout: SessionTimelineLayout) -> some View {
        let height = SessionLayout.networkHeight
        Group {
            switch timeline.network {
            case let .seen(_, _, _, total):
                SessionLane(name: SessionText.network, height: height, total: total, probe: "network") {
                    VStack(alignment: .leading, spacing: 0) {
                        SessionMarksView(layout: layout)
                        SessionBarsView(network: layout.network)
                            .frame(width: laneWidth, height: height)
                            .frameProbe("network.bars")
                    }
                    .frame(width: laneWidth, alignment: .topLeading)
                }
            case let .notWatched(words):
                SessionUnwatchedLane(name: SessionText.network, height: height, words: words, probe: "network")
            }
        }
        .sessionElement(SessionSpoken.network(timeline, tallest: layout.network.tallest, formatter: formatter))
    }

    /// The Files lane, while files are watched. While they are not, `SessionFilesLine` says so under the lanes.
    @ViewBuilder private func files(_ layout: SessionTimelineLayout) -> some View {
        if case let .seen(reads, total) = timeline.files {
            SessionLane(name: SessionText.files, height: SessionLayout.filesHeight, total: total, probe: "files") {
                SessionReadsView(reads: reads, layout: layout)
                    .frame(width: laneWidth, alignment: .topLeading)
                    .frame(minHeight: SessionLayout.filesHeight, alignment: .topLeading)
            }
            .sessionElement(SessionSpoken.files(timeline, formatter: formatter))
        }
    }
}

extension View {
    /// Makes a lane or a row one element for VoiceOver, with a reading from `SessionSpoken`.
    ///
    /// It says that it is text: SwiftUI gives an element put together from parts no kind otherwise, and hands its value
    /// on as the description of one (views.md §12.13, `SessionTreeTests`).
    func sessionElement(_ reading: SpokenElement) -> some View {
        accessibilityElement(children: .ignore)
            .spoken(reading)
            .accessibilityAddTraits(.isStaticText)
    }
}

/// A card's title with the words beside it, if there are any (B7: `.lbl` and `t-caption ink3`, 12 apart): `caption` at
/// weight 600 and `caption`, both in `ink-3`. A heading for VoiceOver, with the words as its value.
struct SessionCardTitle: View {
    let title: String
    let caption: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: SessionLayout.titleGap) {
            Text(verbatim: title)
                .networkType(.caption, weight: NetworkStyle.label)
                .fixedSize()
            if let caption {
                Text(verbatim: caption)
                    .sightType(.caption)
                    .agentsWrapped()
            }
        }
        .foregroundStyle(SightColor.ink3)
        .accessibilityElement(children: .ignore)
        .spoken(SpokenElement(label: title, value: caption ?? ""))
        .accessibilityAddTraits(.isHeader)
    }
}

/// A lane (B7): its name, what is drawn in it and its total, 12 apart. The name and the total are centred on the lane's
/// own height at its foot, so that marks above the bars do not move them. Words that do not fit wrap. A total that
/// nothing says leaves its column empty, and the lane keeps its place.
struct SessionLane<Content: View>: View {
    let name: String
    let height: CGFloat
    let total: String?
    let probe: String
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .bottom, spacing: SessionLayout.laneColumnGap) {
            SessionLaneName(name: name, height: height, probe: probe)
            content
                .frameProbe("\(probe).lane")
            Text(verbatim: total ?? "")
                .sightType(.caption)
                .foregroundStyle(SightColor.ink3)
                .multilineTextAlignment(.trailing)
                .agentsWrapped()
                .frame(width: SessionLayout.laneTotalWidth, alignment: .trailing)
                .frame(minHeight: height)
                .frameProbe("\(probe).total")
        }
        .frameProbe(probe)
    }
}

/// A lane that could not be watched: its name and the words that say so in the lane's place, with no line, bar or
/// baseline, so that it is not read as a lane where nothing happened.
struct SessionUnwatchedLane: View {
    let name: String
    let height: CGFloat
    let words: String
    let probe: String

    var body: some View {
        HStack(alignment: .bottom, spacing: SessionLayout.laneColumnGap) {
            SessionLaneName(name: name, height: height, probe: probe)
            Text(verbatim: words)
                .sightType(.caption)
                .foregroundStyle(SightColor.ink2)
                .agentsWrapped()
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(minHeight: height)
                .frameProbe("\(probe).words")
        }
        .frameProbe(probe)
    }
}

/// A lane's name (B7: `t-caption ink2`, 76 wide).
struct SessionLaneName: View {
    let name: String
    let height: CGFloat
    let probe: String

    var body: some View {
        Text(verbatim: name)
            .sightType(.caption)
            .foregroundStyle(SightColor.ink2)
            .agentsWrapped()
            .frame(width: SessionLayout.laneNameWidth, alignment: .leading)
            .frame(minHeight: height)
            .frameProbe("\(probe).name")
    }
}

/// The line that says files are not watched (B7: `border-top: 1px dashed var(--line-strong)`): the words in `caption`
/// and `ink-2` under a dashed `line-strong` rule, 2 pt thick with Increase Contrast (X3). It draws no button: there is
/// nothing to turn on yet.
struct SessionFilesLine: View {
    let words: String

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.sightIncreasedContrast) private var contrastOverride

    var body: some View {
        let border = SessionLayout.filesBorder(
            increasedContrast: increasedContrast(contrastOverride, system: contrast)
        )
        Text(verbatim: words)
            .sightType(.caption)
            .foregroundStyle(SightColor.ink2)
            .agentsWrapped()
            .frameProbe("files.words")
            .padding(.top, SessionLayout.filesWordsTop)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) {
                SessionRule()
                    .stroke(SightColor.lineStrong, style: StrokeStyle(lineWidth: border, dash: SystemLayout.noteDash))
                    .frame(height: border)
                    .frameProbe("files.border")
            }
            .frameProbe("files.off")
    }
}

/// A line along the middle of a rectangle.
struct SessionRule: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}
