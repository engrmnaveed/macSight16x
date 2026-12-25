// SPDX-License-Identifier: Apache-2.0

import SwiftUI

// Sample data and previews are for debug builds: previews and tests. A release build has neither.
#if DEBUG

    /// Glance with the agents under its strip, for previews and the frame checks.
    @MainActor
    enum GlanceActorsPreviewContent {
        /// One thing Glance shows: its header's sentence, what stands under the strip, whether something needs the
        /// person, and the row under the pointer.
        struct Shot {
            var status = GlanceStatus(sentence: "All quiet.", detail: "2 agents working.")
            var actors: GlanceActors?
            var needsYou = false
            var isOffline = false
            var pointed: String?
        }

        static let shots: [String: Shot] = [
            "glance-actors": Shot(actors: GlanceActorsSamples.withApps),
            "glance-actors-day": Shot(actors: GlanceActorsSamples.atTenOhTwo),
            "glance-actors-open": Shot(actors: GlanceActorsSamples.claudeCodeOpen),
            "glance-actors-open-short": Shot(actors: GlanceActorsSamples.shortOpen),
            "glance-actors-open-bot": Shot(actors: GlanceActorsSamples.openClawOpen),
            "glance-actors-open-online": Shot(actors: GlanceActorsSamples.onlineOpen),
            "glance-actors-pointed": Shot(actors: GlanceActorsSamples.claudeCodeOpen, pointed: "row.0"),
            "glance-actors-loading": Shot(actors: .loading(.activeNow)),
            "glance-actors-empty": Shot(status: live, actors: GlanceActorsSamples.empty),
            "glance-actors-unavailable": Shot(status: live, actors: GlanceActorsSamples.unavailable),
            "glance-actors-little": Shot(status: quiet("1 agent working."), actors: GlanceActorsSamples.veryLittle),
            "glance-actors-much": Shot(status: quiet("9 agents working."), actors: GlanceActorsSamples.veryMuch),
            "glance-actors-offline": Shot(
                status: quiet("This Mac is offline."), actors: GlanceActorsSamples.offline, isOffline: true
            ),
            "glance-actors-behind": Shot(status: live, actors: GlanceActorsSamples.behind),
            "glance-actors-sampled": Shot(
                status: GlanceStatus(sentence: "Vitals are live.", detail: "2 agents running."),
                actors: GlanceActorsSamples.sampled
            ),
            "glance-actors-needs-you": Shot(
                status: GlanceStatus(sentence: "One thing needs you now.", detail: "2 agents working."),
                actors: GlanceActorsSamples.withApps,
                needsYou: true
            ),
        ]

        private static let live = GlanceStatus(sentence: "Vitals are live.", detail: nil)

        private static func quiet(_ detail: String) -> GlanceStatus {
            GlanceStatus(sentence: "All quiet.", detail: detail)
        }

        /// Controls that do nothing, all of them there.
        static let everything = GlanceActorActions(toggle: { _ in }, openAgents: {})

        /// The solid content of Glance, without its chrome.
        static func content(_ shot: Shot) -> some View {
            GlanceVitalsView(
                model: model(shot),
                waitsForStatus: shot.actors?.isLoading == true,
                onOpenApp: {},
                accessory: EmptyView(),
                needsYou: shot.needsYou ? NeedsYouStandIn() : nil,
                middle: shot.actors.flatMap { GlanceActorsRegion($0, actions: everything) }
            )
            .environment(\.rowUnderPointer, shot.pointed)
        }

        static func model(_ shot: Shot) -> GlanceVitalsModel {
            GlanceVitalsModel(
                status: shot.status,
                meter: shot.isOffline ? GlanceSamples.offlineMeter : GlanceSamples.calmMeter,
                tiles: shot.isOffline ? GlanceSamples.offlineTiles : GlanceSamples.tiles,
                now: GlanceSamples.now
            )
        }

        /// Stands where the card for what needs the person will (A4), to show its place. It is not that card.
        struct NeedsYouStandIn: View {
            var body: some View {
                Text(verbatim: "What needs you now")
                    .sightType(.bodyStrong)
                    .foregroundStyle(SightColor.ink)
                    .padding(SightSpacing.space4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(SightColor.surface1)
            }
        }
    }

    /// Glance with rows that open and close, one at a time.
    private struct GlanceWithActors: View {
        @State private var open: GlanceDisclosure?

        var body: some View {
            GlanceView(
                .strip(GlanceSamples.calm),
                actors: GlanceActorsSamples.list(open: opened),
                actions: GlanceActions(
                    tiles: [],
                    onSelectTile: { _ in },
                    onBack: {},
                    onToggle: { open = open == $0 ? nil : $0 },
                    onOpenWindow: { _ in }
                )
            )
        }

        private var opened: GlanceActorList.Opened? {
            switch open {
            case .online: .online
            case let .row(id) where id == GlanceActorsSamples.openClaw.id:
                .row(id, GlanceActorsSamples.openClawPlaces)
            case let .row(id): .row(id, GlanceActorsSamples.claudeCodePlaces)
            case nil: nil
            }
        }
    }

    #Preview("A3 Glance, rows that open · dark") {
        GlancePreviewFrame(scheme: .dark, width: GlanceWindow.width) { GlanceWithActors() }
    }

    #Preview("A3 Glance, rows that open · light") {
        GlancePreviewFrame(scheme: .light, width: GlanceWindow.width) { GlanceWithActors() }
    }

    #Preview("F1 Glance, states · dark") {
        HStack(alignment: .top) {
            ForEach(["loading", "empty", "unavailable", "little", "much", "offline"], id: \.self) { state in
                if let shot = GlanceActorsPreviewContent.shots["glance-actors-\(state)"] {
                    GlancePreviewFrame(scheme: .dark) { GlanceActorsPreviewContent.content(shot) }
                }
            }
        }
    }
#endif
