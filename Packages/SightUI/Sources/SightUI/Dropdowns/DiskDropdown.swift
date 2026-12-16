// SPDX-License-Identifier: Apache-2.0

import Foundation
import SightCore

/// Everything the disk dropdown draws (A7d): the startup volume's free space, the drives' read and write rates over
/// the span, each volume with its free space, and the top users by disk.
///
/// The free space is `disk.space.available`, the figure Finder shows (decision #40 f). The rates are the drives'
/// together, not any volume's: the system counts at the drive (`docs/engineering/vitals/disk.md` §4). There is no
/// health: no source gives it (decision #40 d). "Now" is given, never read from a clock here.
public struct DiskDropdown: Sendable, Codable, Hashable {
    /// One volume: its name, whether it is inside the Mac, and its free space and size.
    ///
    /// A volume's name and instance are observed text: shown only as plain text, never built into a sentence, and
    /// never printed.
    public struct Volume: Sendable, Codable, Hashable {
        /// What tells this volume from another with the same name: its file-system UUID, or where it is mounted.
        /// Untrusted; used only to keep the volumes in a fixed order, never opened, matched or logged.
        public let instance: ObservedString
        /// The volume's name as Finder shows it. Untrusted.
        public let name: Observed<ObservedString>
        /// Whether this is the volume the Mac started from.
        public let isStartup: Observed<Bool>
        /// Whether the volume is on a drive inside the Mac.
        public let isInternal: Observed<Bool>
        /// Space available for files a person keeps, in bytes, as Finder shows it (`disk.space.available`).
        public let available: VitalMetric
        /// The volume's size in bytes, unknown until it is read.
        public let total: Observed<Int64>

        /// Makes a volume.
        public init(
            instance: ObservedString,
            name: Observed<ObservedString>,
            isStartup: Observed<Bool>,
            isInternal: Observed<Bool>,
            available: VitalMetric,
            total: Observed<Int64>
        ) {
            self.instance = instance
            self.name = name
            self.isStartup = isStartup
            self.isInternal = isInternal
            self.available = available
            self.total = total
        }
    }

    /// Bytes read per second by every counted drive, together: the chart's first line.
    public let read: VitalMetric
    /// Bytes written per second to every counted drive, together: the chart's second line.
    public let write: VitalMetric
    /// The volumes in the order they are shown (`ordered(_:)`), or why there are none to show.
    public let volumes: Observed<[Volume]>
    /// The top users by bytes read plus written, or why there are none. Always a list of disk: another measure's list
    /// is not one, and is taken as not covered.
    public let topUsers: Observed<ProcessList>
    /// The moment the dropdown shows.
    public let now: Date
    /// How much history the chart shows.
    public let span: DropdownSpan

    /// Makes the dropdown's content. The volumes are put in the order they are shown, and a list that is not of disk
    /// is not a list of top users here.
    public init(
        read: VitalMetric,
        write: VitalMetric,
        volumes: Observed<[Volume]>,
        topUsers: Observed<ProcessList>,
        now: Date,
        span: DropdownSpan = .lastHour
    ) {
        self.read = read
        self.write = write
        self.volumes = switch volumes {
        case let .known(list): .known(Self.ordered(list))
        case let .unknown(reason): .unknown(reason)
        }
        self.topUsers = switch topUsers {
        case let .known(list) where list.measure != .disk: .unknown(.notCovered)
        default: topUsers
        }
        self.now = now
        self.span = span
    }

    /// Decodes the dropdown and keeps the initializer's rules.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            read: container.decode(VitalMetric.self, forKey: .read),
            write: container.decode(VitalMetric.self, forKey: .write),
            volumes: container.decode(Observed<[Volume]>.self, forKey: .volumes),
            topUsers: container.decode(Observed<ProcessList>.self, forKey: .topUsers),
            now: container.decode(Date.self, forKey: .now),
            span: container.decode(DropdownSpan.self, forKey: .span)
        )
    }

    /// The chart's window: the span that ends now.
    public var window: DateInterval {
        span.window(endingAt: now)
    }

    // MARK: Order

    /// The volumes in the order they are shown: the startup volume first, then the others by the name shown, without
    /// regard to case and with numbers by their value ("Disk 2" before "Disk 10"), and two volumes with one name by
    /// their instance. Nothing depends on the order they were given in. A name with nothing readable is ordered as
    /// the words that stand for it.
    static func ordered(_ volumes: [Volume]) -> [Volume] {
        volumes.sorted { first, second in
            if first.isStartupVolume != second.isStartupVolume {
                return first.isStartupVolume
            }
            let (name, other) = (first.shownName, second.shownName)
            switch name.compare(other, options: [.caseInsensitive, .numeric]) {
            case .orderedAscending: return true
            case .orderedDescending: return false
            case .orderedSame: break
            }
            if name != other {
                return name < other
            }
            return (first.instance.untrusted, first.instance.isTruncated ? 1 : 0)
                < (second.instance.untrusted, second.instance.isTruncated ? 1 : 0)
        }
    }

    /// The volume the Mac started from, when the volumes are known and exactly one says it is. With two that say so,
    /// there is no way to tell which is meant, and the choice is not made by name: there is none. The feed marks
    /// exactly one (views.md §6.8).
    var startup: Volume? {
        guard case let .known(list) = volumes else { return nil }
        let candidates = list.filter(\.isStartupVolume)
        return candidates.count == 1 ? candidates.first : nil
    }

    // MARK: The header

    /// The header's value: the startup volume's free space. A free figure that cannot be right (above the volume's
    /// size, below zero, not a number, out of range) is the dash, as in its row. A free figure that is a state keeps
    /// its
    /// look, words and help tag. Not the startup volume's, nor another's, while there is no one startup volume among
    /// the volumes; before they are read it is a block, and where they cannot be, "Unavailable".
    func headerReadout(_ formatter: SightFormatter) -> VitalReadout {
        let unavailable = VitalReadout(
            shown: .word(VitalsText.unavailableShown),
            spoken: VitalsText.unavailableSpoken(nil)
        )
        switch volumes {
        case .unknown(.notReported):
            return VitalReadout(shown: .placeholderBlock, spoken: VitalsText.notReadYetSpoken)
        case .unknown(.notCovered):
            return unavailable
        case .known:
            guard let startup else { return unavailable }
            switch startup.space(window: window, formatter: formatter).free {
            case let .state(readout): return readout
            case .size(nil): return VitalReadout(shown: .invalid, spoken: VitalsText.invalidSpoken)
            case let .size(quantity?): return VitalReadout(shown: .quantity(quantity), spoken: quantity.spokenText)
            }
        }
    }

    /// The header's second line: "free of 994 GB", read "free of 994 gigabytes". Left out, never "free of 0", while
    /// the startup volume's size is unknown or cannot be right.
    func detail(_ formatter: SightFormatter) -> DropdownDetail? {
        guard let startup, case let .size(quantity?)? = startup.space(window: window, formatter: formatter).total
        else { return nil }
        return DropdownDetail(
            shown: DiskDropdownText.freeOfTotal(quantity.text),
            spoken: DiskDropdownText.freeOfTotal(quantity.spokenText)
        )
    }

    // MARK: The rates

    /// A rate as written and read: exact, never the compact form of a tile, with every state in its own words.
    func rateReadout(_ metric: VitalMetric, _ formatter: SightFormatter) -> VitalReadout {
        VitalReadout(metric: metric, window: window, scale: .fraction, formatter: formatter)
    }

    /// The chart's lines: reads, solid, then writes, dashed, each drawn from its own metric.
    var chartSeries: [ChartSeries] {
        [
            ChartSeries(label: DiskDropdownText.read, metric: read, line: .solid),
            ChartSeries(label: DiskDropdownText.write, metric: write, line: .dashed),
        ]
    }

    /// The row of rates now, each with its legend key: Read from the read metric, Write from the write metric.
    func rateRows(_ formatter: SightFormatter) -> [DiskRateRow] {
        chartSeries.map { DiskRateRow(label: $0.label, line: $0.line, readout: rateReadout($0.metric, formatter)) }
    }
}

/// One rate beside its legend key, in the row under the volumes.
struct DiskRateRow: Hashable {
    let label: String
    let line: ChartLine
    let readout: VitalReadout
}

// MARK: - A volume

extension DiskDropdown.Volume {
    /// Whether the volume says it is the one the Mac started from.
    var isStartupVolume: Bool {
        isStartup == .known(true)
    }

    /// Whether the volume says it is not inside the Mac. A volume that does not say is not taken for external.
    var isExternal: Bool {
        isInternal == .known(false)
    }

    /// The name as it is shown, or the words for one with nothing readable.
    var shownName: String {
        ProcessList.shownName(name)
    }

    /// A reading in bytes as whole bytes, or `nil` when it cannot be right: not finite, below zero or past what a size
    /// can hold.
    private static func wholeBytes(_ reading: Double) -> Int64? {
        VitalUnit.bytes.value(of: reading).flatMap { Int64(exactly: $0.rounded(.toNearestOrAwayFromZero)) }
    }

    /// The volume's space at the end of a window.
    ///
    /// The free space is the metric's value now, as whole bytes; the share used is worked out from that same figure
    /// and the size, so the bar and the line cannot disagree. Free space above the size cannot be right: it is the
    /// dash and there is no bar. A size of zero or less cannot be right either. A free figure that is not known is its
    /// state, and then there is no bar: never zero, and never a full or an empty bar. A size that is not reported,
    /// for either cause, leaves the free figure alone, which was read; it has no bar, since there is no whole.
    func space(window: DateInterval, formatter: SightFormatter) -> DiskVolumeSpace {
        var freeBytes: Int64?
        var free: DiskVolumeSpace.Part
        switch available.state(at: window.end) {
        case let .value(reading):
            freeBytes = Self.wholeBytes(reading)
            free = .size(freeBytes.flatMap { formatter.byteSizeQuantity($0) })
        case .notReadYet, .unavailable, .noReading:
            free = .state(VitalReadout(metric: available, window: window, scale: .fraction, formatter: formatter))
        }
        var totalBytes: Int64?
        let total: DiskVolumeSpace.Part?
        switch self.total {
        case let .known(bytes):
            totalBytes = bytes > 0 ? bytes : nil
            total = .size(totalBytes.flatMap { formatter.byteSizeQuantity($0) })
        case .unknown:
            total = nil
        }
        if let known = freeBytes, let whole = totalBytes, known > whole {
            freeBytes = nil
            free = .size(nil)
        }
        let used = freeBytes.flatMap { known in totalBytes.map { Double($0 - known) / Double($0) } }
        return DiskVolumeSpace(free: free, total: total, usedShare: used)
    }
}

/// What a volume's space says at the end of a window: its free space and size, the line they make, and the share of
/// the volume that is used, which draws the bar (`DiskDropdown.Volume.space(window:formatter:)`).
struct DiskVolumeSpace: Hashable {
    /// A size as written, "—" for one that cannot be right, or the state that stands in its place.
    enum Part: Hashable {
        /// The size, or `nil` when it cannot be right.
        case size(SightFormatter.Quantity?)
        /// Not read yet, unavailable or no reading, with its look and words.
        case state(VitalReadout)
    }

    let free: Part
    /// The size, or `nil` when it is not reported: the free space is then shown alone.
    let total: Part?
    /// The used share of the volume, from 0 to 1, or `nil` for no bar.
    let usedShare: Double?

    /// The free figure when it is a state without a size, drawn and read in place of the line.
    var state: VitalReadout? {
        if case let .state(readout) = free {
            return readout
        }
        return nil
    }

    /// The help tag of that state, when the source gave a cause: "Not available on this Mac."
    var help: String? {
        state?.help
    }

    /// "412 GB free of 994 GB", read "412 gigabytes free of 994 gigabytes"; "80 GB free" while the size is not
    /// reported; `nil` while the free figure is a state. A figure that cannot be right is the dash, read as no valid
    /// reading.
    var line: DropdownDetail? {
        guard case let .size(freeSize) = free else { return nil }
        let freeShown = freeSize?.text ?? SightFormatter.placeholder
        let freeSpoken = freeSize?.spokenText ?? VitalsText.invalidSpoken
        guard let total else {
            return DropdownDetail(
                shown: DiskDropdownText.free(freeShown),
                spoken: DiskDropdownText.free(freeSpoken)
            )
        }
        guard case let .size(totalSize) = total else { return nil }
        return DropdownDetail(
            shown: DiskDropdownText.freeOf(freeShown, totalSize?.text ?? SightFormatter.placeholder),
            spoken: DiskDropdownText.freeOf(freeSpoken, totalSize?.spokenText ?? VitalsText.invalidSpoken)
        )
    }
}

extension DiskDropdown.Volume: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A fixed placeholder. The name and the instance are never printed.
    public var description: String {
        "<volume>"
    }

    /// A fixed placeholder. The name and the instance are never printed.
    public var debugDescription: String {
        description
    }

    /// An empty mirror, so that dumping a volume does not print its name.
    public var customMirror: Mirror {
        Mirror(self, children: EmptyCollection<Mirror.Child>())
    }
}
