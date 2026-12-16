// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

// Sample data and previews are for debug builds: previews and tests. A release build has neither.
#if DEBUG

    /// Sample data for previews and tests of the network dropdown (A7c).
    ///
    /// The values now are the copy guide's sample vitals (§8): ↓ 4.2 MB/s and ↑ 310 KB/s, and the private address
    /// 192.168.1.24. The hour of history follows the shape of the frame's chart and ends at the value now. Every
    /// address is a private or documentation one (192.168.0.0/16, 2001:db8::/32); nothing is read from any Mac.
    /// Illustrative only, never a measurement.
    enum NetworkDropdownSamples {
        static let now = GlanceSamples.now

        /// A reading every five seconds over the hour before now, following the frame's polyline: x from 0 to 288
        /// across the hour, y from the top of the chart's 72; `value` maps a height to a rate.
        private static func series(_ shape: [(Double, Double)], value: (Double) -> Double) -> VitalSeries {
            let points = (0 ... 720).map { step in
                let across = Double(step) / 720 * 288
                let index = shape.lastIndex { $0.0 <= across } ?? 0
                let start = shape[index]
                let end = index + 1 < shape.count ? shape[index + 1] : start
                let share = end.0 > start.0 ? (across - start.0) / (end.0 - start.0) : 0
                let down = start.1 + (end.1 - start.1) * share
                return VitalPoint(time: now.addingTimeInterval(Double(step * 5 - 3600)), reading: .known(value(down)))
            }
            return VitalSeries(readInterval: 5, points: points)
        }

        private static func available(_ series: VitalSeries) -> VitalMetric {
            VitalMetric(unit: .bytesPerSecond, availability: .available, series: series)
        }

        // MARK: The frame's chart (A7c: a top of 8 MB/s)

        private static let receivedShape: [(Double, Double)] = [
            (0, 60), (24, 58), (48, 50), (62, 9), (76, 14), (90, 52), (110, 48), (130, 56), (150, 40), (168, 54),
            (192, 50), (216, 44), (240, 38), (264, 30), (288, 34),
        ]
        /// Under 1 MB/s all hour, as the frame's description says, ending at 310 KB/s.
        private static let sentShape: [(Double, Double)] = [
            (0, 69), (48, 68), (90, 67), (130, 66), (168, 64), (180, 68), (216, 67), (240, 68), (264, 67),
            (288, 69.21),
        ]

        private static func megabytes(_ down: Double) -> Double {
            ((72 - down) / 72 * 8_000_000).rounded()
        }

        static let received = available(series(receivedShape, value: megabytes))
        static let sent = available(series(sentShape, value: megabytes))

        // MARK: Ports

        static func port(
            counted: Observed<Bool> = .known(true),
            isUp: Bool = true,
            ipv4: [String] = [],
            ipv6: [String] = []
        ) -> NetworkDropdown.Port {
            NetworkDropdown.Port(
                isCounted: counted,
                isUp: isUp,
                ipv4Addresses: ipv4.map { ObservedString($0) },
                ipv6Addresses: ipv6.map { ObservedString($0) }
            )
        }

        /// A Wi-Fi port with its address, and loopback, which is not a port and has an address too.
        static let ports: Observed<[NetworkDropdown.Port]> = .known([
            port(ipv4: ["192.168.1.24"], ipv6: ["2001:db8::24"]),
            port(counted: .known(false), ipv4: ["127.0.0.1"]),
        ])

        /// A dropdown with the sample's rates, unless others are given.
        static func dropdown(
            ports: Observed<[NetworkDropdown.Port]>,
            isOffline: Bool = false,
            received: VitalMetric? = nil,
            sent: VitalMetric? = nil
        ) -> NetworkDropdown {
            NetworkDropdown(
                received: received ?? Self.received,
                sent: sent ?? Self.sent,
                isOffline: isOffline,
                ports: ports,
                now: now
            )
        }

        // MARK: A7c

        /// A7c: the frame's rates and address, connected.
        static let network = dropdown(ports: ports)

        /// The states without a value: offline; received inside a gap, so its line breaks and its rate reads "No
        /// reading"; sent with a last reading that cannot be right, so it reads "—"; the facts not read yet.
        static let states: NetworkDropdown = {
            let gap = ObservationGap(from: now.addingTimeInterval(-20), to: now, reason: .sourceFailed)
            let before = { (series: VitalSeries, seconds: TimeInterval) in
                series.points.filter { $0.time < now.addingTimeInterval(-seconds) }
            }
            let inGap = available(VitalSeries(
                readInterval: 5,
                points: before(received.series, 600),
                gaps: gap.map { [$0] } ?? []
            ))
            let negative = VitalPoint(time: now.addingTimeInterval(-1), reading: .known(-310_000))
            let impossible = available(VitalSeries(readInterval: 5, points: before(sent.series, 5) + [negative]))
            return dropdown(
                ports: .unknown(.notReported),
                isOffline: true,
                received: inGap,
                sent: impossible
            )
        }()

        /// Neither rate has a value, each for its own reason: received not read yet, so it is a block after its arrow,
        /// and sent unavailable on this Mac, so it is a word. Neither is drawn as a zero.
        static let rateStates = dropdown(
            ports: ports,
            received: VitalMetric(unit: .bytesPerSecond, availability: .notAnsweredYet, series: .empty),
            sent: VitalMetric(unit: .bytesPerSecond, availability: .unavailable(.notOnThisMac), series: .empty)
        )

        /// The facts were read: a Wi-Fi port that is up, with no address yet.
        static let noAddress = dropdown(ports: .known([port(), port(counted: .known(false), ipv4: ["127.0.0.1"])]))

        /// A port with only an IPv6 address, and not a short one.
        static let ipv6Only = dropdown(ports: .known([port(ipv6: ["2001:db8:85a3::8a2e:370:7334"])]))

        /// The facts cannot be read on this Mac.
        static let unavailable = dropdown(ports: .unknown(.notCovered))

        /// The longest address in the documentation range, 38 characters, which does not fit beside its label.
        static let longest = dropdown(ports: .known([port(ipv6: ["2001:db8:ffff:ffff:ffff:ffff:ffff:ffff"])]))

        /// Two ports up, each with its own address: the row grows by a line.
        static let twoPorts = dropdown(ports: .known([
            port(ipv4: ["192.168.1.24"]),
            port(ipv6: ["2001:db8:85a3::8a2e:370:7334"]),
        ]))
    }
#endif
