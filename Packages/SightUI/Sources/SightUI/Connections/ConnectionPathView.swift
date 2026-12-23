// SPDX-License-Identifier: Apache-2.0

import SwiftUI

/// The path diagram (B10; views.md §15.8): the actor, the process, the host, and the address and port, each a node on
/// `surface-2`, joined by lines, with the verdict's glyph and word over the line before the address.
///
/// Nothing in a node is cut: where the nodes do not fit on one line of text each, the widest before the address give
/// way first and their words wrap, and the address only after them (`ConnectionsLayout.path`), a host and an address by
/// character, so the end that says whose a host is stays. One element for VoiceOver (`ConnectionsSpoken.path`).
struct ConnectionPathView: View {
    let path: ConnectionPath

    var body: some View {
        ConnectionPathLayout {
            actorNode
            line
            if let process = path.process {
                node(process, probe: "process")
                line
            }
            node(path.host, probe: "host")
            verdict
            node(path.address, probe: "address")
        }
        .frameProbe("path")
        .accessibilityElement(children: .ignore)
        .spoken(ConnectionsSpoken.path(path))
    }

    /// The actor's node: its mark, where it has one, then its name over the project.
    private var actorNode: some View {
        HStack(spacing: ConnectionsLayout.tileGap) {
            if let mark = path.mark {
                ActivityActorMark(actor: mark)
                    .frameProbe("path.mark")
            }
            words(path.actor, probe: "actor")
        }
        .modifier(ConnectionPathNodeShape())
        .frameProbe("path.actor")
    }

    private func node(_ node: ConnectionPath.Node, probe: String) -> some View {
        words(node, probe: probe)
            .modifier(ConnectionPathNodeShape())
            .frameProbe("path.\(probe)")
    }

    /// A node's title over its smaller line.
    private func words(_ node: ConnectionPath.Node, probe: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(node.title.text)
                .sightType(ActivityStyle.cell(node.style))
                .foregroundStyle(node.isKnown ? SightColor.ink : SightColor.ink2)
                .frameProbe("path.\(probe).title")
            if let caption = node.caption {
                Text(caption.text)
                    .sightType(.caption)
                    .foregroundStyle(SightColor.ink3)
                    .frameProbe("path.\(probe).caption")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// A plain line between two nodes.
    private var line: some View {
        ConnectionPathRule(ink: SightColor.lineStrong, isBroken: false)
            .layoutValue(key: ConnectionPathLayout.Part.self, value: .line)
            .frameProbe("path.line")
    }

    /// The verdict's part of the line: the glyph and the word over it.
    private var verdict: some View {
        let look = ConnectionVerdictLook(path.verdict)
        return HStack(spacing: SightSpacing.space1) {
            if let symbol = look.symbol {
                Image(systemName: symbol)
                    .font(.system(size: ConnectionsLayout.verdictGlyph, weight: .semibold))
                    .frameProbe("path.verdict.glyph")
            }
            Text(verbatim: path.verdictText)
                .sightType(.micro)
                .frameProbe("path.verdict.word")
        }
        .foregroundStyle(look.ink)
        .fixedSize()
        .padding(.horizontal, SightSpacing.space1)
        .padding(.top, ConnectionsLayout.verdictTop)
        .frame(minWidth: ConnectionsLayout.verdictWidth)
        .frame(height: ConnectionsLayout.nodeHeight, alignment: .top)
        .background { ConnectionPathRule(ink: look.lineInk, isBroken: look.isBroken) }
        .layoutValue(key: ConnectionPathLayout.Part.self, value: .verdict)
        .frameProbe("path.verdict")
    }
}

/// A node's shape (B10): at least 40 high, on `surface-2` with `radius-md` corners. It takes the width it is given.
private struct ConnectionPathNodeShape: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(ConnectionsLayout.nodeInsets)
            .frame(maxWidth: .infinity, minHeight: ConnectionsLayout.nodeHeight, alignment: .leading)
            .background(
                SightColor.surface2,
                in: RoundedRectangle(cornerRadius: SightRadius.radiusMd, style: .continuous)
            )
    }
}

/// A line across the room it is given, one point high in the middle of it: whole, or broken into the dashes a second
/// chart series has (`stroke-dash-on`, `stroke-dash-off`).
struct ConnectionPathRule: View {
    let ink: Color
    let isBroken: Bool

    /// The line from the leading edge to the trailing one.
    private struct Across: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: rect.minX, y: rect.midY))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
            }
        }
    }

    var body: some View {
        Across()
            .stroke(ink, style: StrokeStyle(
                lineWidth: HairlineDivider.width,
                dash: isBroken ? [SightStroke.strokeDashOn, SightStroke.strokeDashOff] : []
            ))
            .frame(height: HairlineDivider.width)
    }
}

/// The diagram's parts from left to right, centred on the tallest, at the widths `ConnectionsLayout.path` gives.
struct ConnectionPathLayout: Layout {
    /// What a part is.
    enum Part: LayoutValueKey {
        case node
        case line
        case verdict

        static let defaultValue = Part.node
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let width = proposal.width ?? ConnectionsLayout.paneWidth
        let heights = zip(subviews, widths(subviews, in: width)).map { subview, width in
            subview.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        }
        return CGSize(width: width, height: heights.max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        var leading = bounds.minX
        for (subview, width) in zip(subviews, widths(subviews, in: bounds.width)) {
            subview.place(
                at: CGPoint(x: leading, y: bounds.midY),
                anchor: .leading,
                proposal: ProposedViewSize(width: width, height: nil)
            )
            leading += width
        }
    }

    /// Each part's width in a diagram `width` wide.
    private func widths(_ subviews: Subviews, in width: CGFloat) -> [CGFloat] {
        // Rounded up to a whole point, so that words that fit are never wrapped by a fraction of one.
        let ideal = subviews.map { $0.sizeThatFits(.unspecified).width.rounded(.up) }
        let parts = subviews.map { $0[Part.self] }
        let verdict = zip(parts, ideal).filter { $0.0 == .verdict }.map(\.1).reduce(0, +)
        let shared = ConnectionsLayout.path(
            width: width,
            ideal: zip(parts, ideal).filter { $0.0 == .node }.map(\.1),
            lines: parts.count { $0 == .line },
            verdict: verdict
        )
        var nodes = shared.nodes.makeIterator()
        return zip(parts, ideal).map { part, ideal in
            switch part {
            case .node: nodes.next() ?? 0
            case .line: shared.line
            case .verdict: ideal
            }
        }
    }
}
