// SPDX-License-Identifier: Apache-2.0

import S3Shared
import SightCapture

/// Counts a capture as it comes. Packets are read up to their transport header, counted and dropped; only when a
/// sample file was asked for are some held, in memory, until the truth says which are the lab's.
struct Tally {
    /// What an interface description said, as far as it is needed.
    private struct Interface {
        var description: PcapngInterface
        var kind: InterfaceKind
    }

    private struct LinkKey: Hashable {
        var interface: InterfaceKind
        var link: UInt16
        var inner: UInt16?
    }

    private struct LinkCounts {
        var packets: UInt64 = 0
        var bytes: UInt64 = 0
        var shapes: [PacketShape: UInt64] = [:]
    }

    /// The most kinds of link kept apart. Link types come from the capture's own description blocks; past the limit
    /// a packet counts in the last row's place, `InterfaceKind.other` with link type 65535.
    static let linkLimit = 32

    private(set) var stream = StreamRecord()
    private(set) var tap = TapRecord()
    private(set) var table = FlowTable()
    private(set) var localBlocks = LocalBlocks()
    private var ownLabels = OwnLabels()
    private var packetOptions = PacketOptions()
    private(set) var held: HeldPackets?
    private var links: [LinkKey: LinkCounts] = [:]
    private var labeled: [LabelSource: UInt64] = [:]
    private var byDirection: [DirectionRecord] = []

    private let packetLimit: UInt64
    private var framer = BlockFramer()
    private var interfaces: [Interface] = []

    init(holdsPackets: Bool, packetLimit: UInt64 = .max) {
        held = holdsPackets ? HeldPackets() : nil
        self.packetLimit = packetLimit
    }

    /// Whether the stream broke a rule and is not read further.
    var isRefused: Bool {
        framer.refusal != nil || stream.readerRefusal != nil
    }

    /// Whether as many packets were counted as were asked for. Nothing after the last of them is.
    var isFull: Bool {
        stream.packets >= packetLimit
    }

    mutating func take(_ bytes: ArraySlice<UInt8>) {
        guard !isRefused, !isFull else {
            return
        }
        stream.bytes += UInt64(bytes.count)
        framer.append(bytes)
        while stream.readerRefusal == nil, !isFull, let run = framer.next() {
            read(run)
        }
        stream.framingRefusal = framer.refusal
        stream.secretsDropped = framer.secretsDropped
        stream.bytesLeftOver = UInt64(framer.heldBytes)
    }

    private mutating func read(_ run: BlockFramer.Run) {
        if run.startsSection {
            stream.sections += 1
            interfaces = []
            localBlocks.startSection()
            ownLabels.startSection()
            held?.startSection(run.order)
        }
        var reader = PcapngReader(bytes: run.bytes, keepingBodiesOf: Set(run.types.filter(LocalBlocks.isLocal)))
        var place = 0
        do throws(PcapngReadError) {
            while !isFull, let block = try reader.next() {
                place += 1
                guard place > run.repeated else {
                    continue
                }
                count(block, run.order)
            }
        } catch {
            stream.readerRefusal = PcapngReadError.allCases.firstIndex(of: error).map { UInt64($0) + 1 } ?? 0
            place += 1
        }
        // The blocks read, and the one refused.
        for type in run.types.prefix(max(0, place - run.repeated)) where !LocalBlocks.isLocal(type) {
            countType(type, length: 0)
        }
    }

    private mutating func countType(_ type: UInt32, length: Int) {
        let isCounted = CodeTable.count(UInt64(type), length: length, in: &stream.blockTypes)
        stream.blocksOfOtherTypes += isCounted ? 0 : 1
    }

    private mutating func count(_ block: PcapngBlock, _ order: PcapngByteOrder) {
        if case .section = block {
            return
        }
        localBlocks.pass()
        switch block {
        case .section:
            break
        case let .interface(interface):
            stream.interfaces += 1
            for option in interface.others {
                CodeTable.count(UInt64(option.code), length: option.value.count, in: &stream.interfaceOptions)
            }
            let name = ByteWindow(interface.name?.bytes.untrusted ?? [])
            interfaces.append(Interface(
                description: HeldPackets.bare(interface), kind: InterfaceKind(name, at: 0, limit: 24)
            ))
        case let .packet(packet):
            if let flow = count(packet, order) {
                packetOptions.add(packet, order, flow: flow, section: localBlocks.section)
            }
        case let .other(other):
            if case let .kept(body) = other.content {
                countType(other.blockType, length: body.count)
                localBlocks.add(other.blockType, body, order)
                ownLabels.add(other.blockType, body, order)
            }
        }
    }

    /// Counts a packet, and gives the number of its flow when it belongs to one that is followed.
    private mutating func count(_ packet: PcapngPacket, _ order: PcapngByteOrder) -> UInt32? {
        guard interfaces.indices.contains(Int(packet.interfaceID)) else {
            return nil
        }
        let interface = interfaces[Int(packet.interfaceID)]
        let link = interface.description.linkType
        let wireLength = Int(packet.originalLength)
        stream.packets += 1
        stream.packetBytes += UInt64(wireLength)
        stream.cutPackets += packet.data.count < wireLength ? 1 : 0
        stream.largestCapturedBytes = max(stream.largestCapturedBytes, UInt64(packet.data.count))
        stream.packetsWithComments += packet.comments.isEmpty ? 0 : 1
        let own = ownLabels.read(packet, order)

        var key = LinkKey(interface: interface.kind, link: link.rawValue)
        var labels = PacketLabels()
        var direction = Direction(packet.flags)
        var headers = PacketHeaders(ByteWindow(packet.data.untrusted), link: link, wireLength: wireLength)
        if TapHeader.isTap(link) {
            guard let header = countTapHeader(ByteWindow(packet.data.untrusted)),
                  let inner = ByteWindow(packet.data.untrusted).from(header.length)
            else {
                tap.malformed += 1
                countLink(key, wireLength: wireLength, shape: .malformed)
                return nil
            }
            key = LinkKey(interface: header.interface, link: link.rawValue, inner: header.innerLink.rawValue)
            direction = header.direction == .notStated ? direction : header.direction
            labels.add(.tapProgram, header.program)
            labels.add(.tapEffective, header.effective)
            // Whether the length on the wire counts the tap header is not documented: it is taken to when it can.
            let innerLength = max(inner.count, wireLength - header.length)
            headers = PacketHeaders(inner, link: header.innerLink, wireLength: innerLength)
        }
        addLabels(of: packet, to: &labels)
        ownLabels.compare(own, with: labels)
        countLink(key, wireLength: wireLength, shape: headers.shape)
        guard let ends = headers.ends else {
            return nil
        }
        // Up to here `labels` holds what the first way names, and only that decides about the sample file: by the
        // second way some of the lab's own packets are first of all another program's (`OwnLabels`).
        count(direction, ends.transport, isLabeled: !labels.entries.isEmpty)
        let flow = FlowKey(ends, direction)
        held?.hold(packet, interface: interface.description, flow: flow, labels: labels)
        for (source, program) in own.programs {
            labels.add(source, program)
        }
        return table.count(flow, ends, wireLength: wireLength, labels: labels)
    }

    private mutating func countTapHeader(_ bytes: ByteWindow) -> TapHeader? {
        guard let header = TapHeader(bytes) else {
            return nil
        }
        tap.versionOne += header.version == .one ? 1 : 0
        tap.versionTwo += header.version == .two ? 1 : 0
        let length = UInt64(header.length)
        tap.smallestHeaderBytes = tap.smallestHeaderBytes == 0 ? length : min(tap.smallestHeaderBytes, length)
        tap.largestHeaderBytes = max(tap.largestHeaderBytes, length)
        return header
    }

    /// The label in the packet's block, the draft's option. Options the draft does not define are counted by their
    /// code and length, and not read here.
    private mutating func addLabels(of packet: PcapngPacket, to labels: inout PacketLabels) {
        for process in packet.processes.prefix(1) {
            labels.add(.standardOption, TapHeader.Program(process: process.processID, isLabName: false))
        }
        for option in packet.others {
            CodeTable.count(UInt64(option.code), length: option.value.count, in: &stream.packetOptions)
        }
        for entry in labels.entries {
            labeled[entry.source, default: 0] += 1
        }
    }

    private mutating func countLink(_ key: LinkKey, wireLength: Int, shape: PacketShape) {
        let fits = links[key] != nil || links.count < Self.linkLimit - 1
        let key = fits ? key : LinkKey(interface: .other, link: .max)
        links[key, default: LinkCounts()].packets += 1
        links[key, default: LinkCounts()].bytes += UInt64(wireLength)
        links[key, default: LinkCounts()].shapes[shape, default: 0] += 1
    }

    private mutating func count(_ direction: Direction, _ transport: Transport, isLabeled: Bool) {
        let name = TransportName(transport)
        let index = byDirection.firstIndex { $0.direction == direction && $0.transport == name }
        if index == nil {
            byDirection.append(DirectionRecord(direction: direction, transport: name))
        }
        let place = index ?? byDirection.count - 1
        byDirection[place].packets += 1
        byDirection[place].labeled += isLabeled ? 1 : 0
    }
}

extension Tally {
    /// Puts what was counted, whatever the truth says, into a report.
    func fill(_ report: inout TallyReport) {
        report.stream = stream
        report.tap = tap
        report.directions = byDirection
        report.links = links.map { key, counts in
            LinkRecord(
                interface: key.interface, linkType: UInt64(key.link), innerLinkType: key.inner.map(UInt64.init),
                packets: counts.packets, bytes: counts.bytes,
                shapes: PacketShape.allCases.compactMap { shape in
                    counts.shapes[shape].map { ShapeRecord(shape: shape, packets: $0) }
                }
            )
        }.sorted { ($0.packets, $0.linkType) > ($1.packets, $1.linkType) }
        report.sources = LabelSource.published.map { SourceRecord(source: $0, labeled: labeled[$0] ?? 0) }
        report.localBlocks = localBlocks.record(nil)
        report.ownLabels = ownLabels.counted
        report.others.packetsNotFollowed = table.packetsNotFollowed
    }

    /// Puts into a report what comes of comparing the counts with the truth.
    func compare(with truth: TruthIndex, _ report: inout TallyReport) {
        report.localBlocks = localBlocks.record(truth)
        report.labOptions = packetOptions.record(truth, table, localBlocks)
        Comparison(truth, table).fill(&report)
    }
}

/// A short list of the file format's codes with how often each came.
enum CodeTable {
    static let limit = 24

    /// Counts one; false when the code is new and the list is full.
    @discardableResult
    static func count(_ code: UInt64, length: Int, in list: inout [CodeRecord]) -> Bool {
        let length = UInt64(length)
        if let index = list.firstIndex(where: { $0.code == code }) {
            list[index].count += 1
            list[index].smallestBytes = min(list[index].smallestBytes, length)
            list[index].largestBytes = max(list[index].largestBytes, length)
            return true
        }
        guard list.count < limit else {
            return false
        }
        list.append(CodeRecord(code: code, count: 1, smallestBytes: length, largestBytes: length))
        return true
    }
}
