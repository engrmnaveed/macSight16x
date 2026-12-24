// SPDX-License-Identifier: Apache-2.0

import SightCore
import SwiftUI

/// The lines of the Commands lane (B7: 1 px lines of `ink-3`, 2 inside the lane's edges; X3: from edge to edge).
struct SessionLinesView: View {
    let lines: [CGFloat]

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.sightIncreasedContrast) private var contrastOverride

    var body: some View {
        let inset = SessionLayout.commandInset(increasedContrast: increasedContrast(contrastOverride, system: contrast))
        SessionLinesShape(lines: lines)
            .fill(SightColor.ink3)
            .padding(.vertical, inset)
    }
}

/// Upright lines as high as a rectangle, each `SessionLayout.commandLine` wide from its leading edge.
struct SessionLinesShape: Shape {
    let lines: [CGFloat]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for line in lines {
            path.addRect(CGRect(
                x: rect.minX + line, y: rect.minY, width: SessionLayout.commandLine, height: rect.height
            ))
        }
        return path
    }
}

/// The bars of the Network lane in `ink-3`, standing on a 1 pt baseline in `line` (B7: `border-bottom`), which is drawn
/// where nothing went on too and is broken where that is not known.
struct SessionBarsView: View {
    let network: SessionNetworkBars

    var body: some View {
        VStack(spacing: 0) {
            SessionBarsShape(bars: network.bars)
                .fill(SightColor.ink3)
            SessionGroundShape(ground: network.ground)
                .fill(SightColor.line)
                .frame(height: HairlineDivider.width)
        }
    }
}

/// The line under the bars, in the stretches given, as high as a rectangle.
struct SessionGroundShape: Shape {
    let ground: [SessionNetworkBars.Ground]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for part in ground {
            path.addRect(CGRect(
                x: rect.minX + part.start, y: rect.minY, width: part.end - part.start, height: rect.height
            ))
        }
        return path
    }
}

/// Bars standing on a rectangle's lower edge.
struct SessionBarsShape: Shape {
    let bars: [SessionNetworkBars.Bar]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for bar in bars {
            path.addRect(CGRect(
                x: rect.minX + bar.leading, y: rect.maxY - bar.height, width: bar.width, height: bar.height
            ))
        }
        return path
    }
}

/// What was new, held or stopped, in rows above the bars: a glyph at its time and a word, in the status's color.
///
/// The frame puts them among the bars; here they stand above, where no bar can run through a word, in the room the
/// frame keeps for the sentence under the pointer. A lane with none keeps no room for them.
struct SessionMarksView: View {
    let layout: SessionTimelineLayout

    @Environment(\.sightFormatter) private var formatter

    var body: some View {
        if !layout.marks.isEmpty {
            ZStack(alignment: .topLeading) {
                ForEach(Array(layout.marks.enumerated()), id: \.offset) { place, mark in
                    SessionMarkView(
                        notice: mark.notice,
                        word: SessionSpoken.word(mark, formatter: formatter),
                        isFlipped: mark.isFlipped,
                        place: place
                    )
                    .frame(width: SessionLayout.markRoom, alignment: mark.isFlipped ? .trailing : .leading)
                    .offset(x: mark.leading, y: mark.top)
                }
            }
            .frame(height: CGFloat(layout.markRows) * SessionLayout.markRow, alignment: .topLeading)
        }
    }
}

/// A mark (B7: `t-micro` with a 10 px glyph, 4 apart): `micro`, and with Increase Contrast weight 600, since the status
/// colors have no variant for it (X3, decision #6f). The word says what it is, so neither color nor shape does alone.
struct SessionMarkView: View {
    let notice: ActivityLine.Notice
    let word: String
    let isFlipped: Bool
    let place: Int

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.sightIncreasedContrast) private var contrastOverride

    var body: some View {
        let stronger = increasedContrast(contrastOverride, system: contrast)
        HStack(spacing: SessionLayout.markGap) {
            if !isFlipped {
                glyph
            }
            Text(verbatim: word)
                .networkType(.micro, weight: stronger ? .semibold : TypeStyle.micro.weight)
                .fixedSize()
                .frameProbe("mark.\(place).word")
            if isFlipped {
                glyph
            }
        }
        .foregroundStyle(ActivityLead.color(notice))
    }

    private var glyph: some View {
        Image(systemName: ActivityLead.symbol(notice))
            .font(.system(size: SessionLayout.markGlyph))
            .frame(width: SessionLayout.markGlyph, height: SessionLayout.markGlyph)
            .frameProbe("mark.\(place).glyph")
    }
}

/// The sensitive files read (B7): a diamond in `ink` at its time and what was read in `caption` and `ink` beside it,
/// at weight 600 with Increase Contrast (X3). Words that do not fit wrap, and their row grows.
struct SessionReadsView: View {
    let reads: [AgentSessionTimeline.Read]
    let layout: SessionTimelineLayout

    @Environment(\.sightFormatter) private var formatter
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.sightIncreasedContrast) private var contrastOverride

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0 ..< layout.readRows, id: \.self) { row in
                ZStack(alignment: .topLeading) {
                    ForEach(Array(layout.reads.enumerated()), id: \.offset) { place, read in
                        if read.row == row {
                            diamond(read, place: place)
                            words(read, place: place)
                        }
                    }
                }
                .frame(minHeight: SessionLayout.filesHeight, alignment: .topLeading)
            }
        }
    }

    private func diamond(_ read: SessionTimelineLayout.Read, place: Int) -> some View {
        Rectangle()
            .fill(SightColor.ink)
            .frame(width: SessionLayout.diamond, height: SessionLayout.diamond)
            .rotationEffect(SessionLayout.diamondTurn)
            .frameProbe("read.\(place).diamond")
            .offset(x: read.diamondLeading)
            .padding(.top, SessionLayout.diamondTop)
    }

    private func words(_ read: SessionTimelineLayout.Read, place: Int) -> some View {
        let stronger = increasedContrast(contrastOverride, system: contrast)
        return Text(Self.words(read, of: reads, formatter: formatter))
            .networkType(.caption, weight: stronger ? .semibold : TypeStyle.caption.weight)
            .foregroundStyle(SightColor.ink)
            .multilineTextAlignment(read.isFlipped ? .trailing : .leading)
            .agentsWrapped()
            .frameProbe("read.\(place).words")
            .frame(width: read.room, alignment: read.isFlipped ? .trailing : .leading)
            .padding(.vertical, SessionLayout.readVertical)
            .offset(x: read.wordsLeading)
    }

    /// What a drawn read says: its own words, or how many it stands for.
    nonisolated static func words(
        _ read: SessionTimelineLayout.Read,
        of reads: [AgentSessionTimeline.Read],
        formatter: SightFormatter
    ) -> AttributedString {
        if read.count == 1, reads.indices.contains(read.first) {
            reads[read.first].words.drawn(.caption)
        } else {
            AttributedString(SessionText.reads(formatter.count(read.count)))
        }
    }
}

/// The axis (B7: `t-micro ink3`): the span's start at the leading edge, the round times between, and its end at the
/// trailing edge, in the system's time format. Hidden from VoiceOver: the lanes' readings say the time of each event,
/// and the title says the span.
struct SessionAxisView: View {
    let timeline: AgentSessionTimeline
    let layout: SessionTimelineLayout

    @Environment(\.sightFormatter) private var formatter

    var body: some View {
        ZStack(alignment: .topLeading) {
            if layout.showsStart {
                label(formatter.clockTime(timeline.span.lowerBound))
                    .frameProbe("axis.start")
            }
            ForEach(Array(layout.ticks.enumerated()), id: \.offset) { place, tick in
                label(SessionSpoken.label(tick, in: timeline, formatter: formatter))
                    .frameProbe("axis.\(place)")
                    .frame(width: tick.room)
                    .offset(x: tick.leading)
            }
            label(SessionSpoken.end(timeline, formatter: formatter))
                .frameProbe("axis.end")
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .accessibilityHidden(true)
    }

    private func label(_ text: String) -> some View {
        Text(verbatim: text)
            .sightType(.micro)
            .foregroundStyle(SightColor.ink3)
            .fixedSize()
    }
}
