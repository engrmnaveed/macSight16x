// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore
import SightVitals

/// The copy guide's sample vitals (`docs/design/copy-guide.md` §8), as fixture tables for the hour that ends at the
/// sample day's "now", 10:02.
///
/// Rules the tables keep:
/// - **Demo mode covers what the live sources cover on the Mac the guide describes**, an Apple silicon laptop on
///   battery, and nothing more (docs/engineering/architecture.md §15.1). Each source's table is the live source's
///   table on that Mac; a test builds the live tables and compares. A figure no live source gives (usage by kind of
///   core, the Wi-Fi network's name) is not served, even where the guide shows one. The same holds for the sample Mac
///   without a battery (`DemoMac`), whose battery, power and temperature sources are the live ones' on such a Mac.
/// - **Every figure in the guide's two vitals lines is the value at "now".** The guide's "Vitals" line gives the
///   first, and its "Vitals in detail" line the figures it takes from the dropdown frames (A7a to A7d).
/// - **The hour before "now" is made up**: straight lines between fixed points that follow the guide's timeline
///   (Claude Code starts at 09:12, npm installs at 09:14, npx at 09:26, an upload to GitHub at 09:31, Cursor receives
///   4.1 MB at 09:58), with a fixed ripple on top (`VitalsCurve`).
/// - **Figures the guide does not give are made up** and are written here: core kinds, boot time beyond the uptime,
///   counters, free and purgeable memory (cached memory is what those and used memory leave of the installed memory),
///   the loopback interface, IPv6 addresses (documentation and link-local ranges), volume identifiers, drives.
/// - **Each source is listed once and each metric under one source.** `DemoVitals` keeps the first of a repeat and
///   drops the rest, so every way of reading the hour agrees; a test checks that the tables below hold no repeat.
/// - Nothing here is read from a Mac.
enum SampleVitals {
    /// Bytes in a gibibyte, the unit macOS shows memory in.
    static let gibibyte = 1_073_741_824.0

    /// The size of a memory page on Apple silicon. Memory figures are whole pages.
    static let page = 16384.0

    /// The size of a file system block. Space figures are whole blocks.
    static let block = 4096.0

    /// Every source of the demo hour on a sample Mac, in the order the stream reports one second's reads. The Macs
    /// differ in the last three alone.
    static func sources(now: Date, mac: DemoMac = .laptop) -> [DemoSourceVitals] {
        let same = [
            cpu(now: now), memory(), network(), diskSpace(), diskIO(), gpu(), thermal(), fans(), componentPower(),
        ]
        return switch mac {
        case .laptop: same + [temperature(hasBattery: true), battery(), power()]
        case .withoutBattery: same + [temperature(hasBattery: false), noBattery(), mainsPower()]
        }
    }

    /// A clock time of the sample day, as seconds from midnight.
    static func at(_ hour: Int, _ minute: Int, _ second: Int = 0) -> Int {
        SampleDay.at(hour, minute, second)
    }

    /// The guide's "now", 10:02, as seconds from midnight. Every curve's last anchor is here.
    static let now = SampleDay.now

    /// A coverage table in which every name is exact. A name listed twice is covered once.
    static func exact(_ names: [MetricName]) -> [MetricName: Coverage] {
        Dictionary(names.map { ($0, Coverage.exact) }, uniquingKeysWith: { first, _ in first })
    }
}
