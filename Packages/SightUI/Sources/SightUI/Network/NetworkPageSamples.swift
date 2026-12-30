// SPDX-License-Identifier: Apache-2.0

import Foundation

// Samples are for debug builds: previews and tests. A release build has none.
#if DEBUG

    /// The Network section's pages, B9's and each of F4's, for previews and the frame checks. The sentences are the
    /// ones `SightExplain` gives (views.md §15.2), written out.
    extension NetworkSamples {
        /// The card alone, with none of the day's sentences, for the checks of the card.
        static func card(_ ledger: NetworkLedger) -> NetworkPage {
            .list(NetworkList(card: .byPlace(ledger)))
        }

        /// The sample day's card alone.
        static let cardPage = card(ledger)

        /// The sample day at 10:02, as B9 draws it: the sentences, the rows that show, and how many do not.
        static let day = NetworkPage.list(dayList())

        /// The sample day while this Mac is offline.
        static let dayOffline = NetworkPage.list(dayList(isOffline: true))

        static func dayList(isOffline: Bool = false) -> NetworkList {
            NetworkList(
                headline: "Sight saw this Mac talk to 26 services today.",
                stopped: "At least 1 address Sight doesn't recognize was stopped.",
                notes: [
                    "Sight looked every 5 seconds from 3:00\u{202F}AM to 3:25\u{202F}AM, so short connections may "
                        + "have been missed.",
                    "Sight wasn't running from 3:25\u{202F}AM to 7:41\u{202F}AM, so any connections made then may "
                        + "not be counted.",
                    "Sight doesn't keep what the apps on your list of browsers are connected to, so those places "
                        + "aren't counted.",
                    "Another account's places aren't counted.",
                ],
                card: .byPlace(ledger),
                fold: NetworkFold(words: "15 more services, all in scope or allowed.", showAll: "Show all 28"),
                isOffline: isOffline
            )
        }

        /// A day past every limit, opened: what is listed and does not show, and what is not listed.
        static let dayPastItsLimits = NetworkPage.list(NetworkList(
            headline: "Sight saw this Mac talk to 17,589 services today.",
            card: .byPlace(ledger),
            fold: NetworkFold(words: "17,210 more places, 1 held and 2 stopped.", showAll: nil),
            notListed: [
                "And 1,204 more places, not listed here.",
                "Among them, 3 connections were stopped.",
                "And 40 more places of another account, not listed here.",
            ]
        ))

        /// F4's Very little: one place, and that more will appear.
        static let little = NetworkPage.list(NetworkList(
            headline: "This Mac has talked to 1 service so far.",
            card: .byPlace(NetworkLedger(rows: [wholeRow])),
            closing: "More appear as apps and agents go online."
        ))

        /// F4's Empty, on a day that was watched whole.
        static let empty = NetworkEmpty(
            title: "Nothing yet.",
            detail: "Destinations appear here as soon as something on your Mac goes online."
        )

        /// An empty day in which something may have been missed.
        static let emptyWithGaps = NetworkEmpty(
            title: "Sight has seen nothing go online today.",
            notes: [
                "Sight wasn't running from 3:25\u{202F}AM to 7:41\u{202F}AM, so any connections made then may not be "
                    + "counted.",
                "Sight looks every 5 seconds, so short connections can be missed.",
            ]
        )

        /// While this build has no source of connections (F4's first sentence alone: nothing can be turned on yet).
        static let unavailable = NetworkUnavailable(title: "Connections aren't visible yet.")

        /// F4's Unavailable as the frame words it.
        static let unavailableFramed = NetworkUnavailable(
            title: "Connections aren't visible yet.",
            detail: "Turn on network visibility to see who your Mac is talking to."
        )
    }

#endif
