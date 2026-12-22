// SPDX-License-Identifier: Apache-2.0

import Darwin
import S3Shared

/// One run of the tally: reads a capture from a file descriptor until one of its limits, then compares.
struct TallyRun {
    /// The most taken from the pipe at once.
    static let readBytes = 262_144
    /// The longest one wait for the pipe, so that the limits are looked at at least this often.
    static let waitMs: Int32 = 200

    let options: TallyOptions
    /// How long after the truth file appears the last packets are waited for: a capture tool may hand them on late.
    var lingerNs: UInt64
    private var tally: Tally

    init(_ options: TallyOptions) {
        self.options = options
        lingerNs = UInt64(options.linger) * 1_000_000_000
        tally = Tally(holdsPackets: options.sample != nil, packetLimit: UInt64(options.packets))
    }

    /// Reads `descriptor` to one of the limits, writes the sample file if one was asked for, and gives the report.
    mutating func run(reading descriptor: Int32) -> TallyReport {
        var report = TallyReport()
        report.started = .now()
        report.ending = read(descriptor)
        // From here on the capture tool has nobody to write to: closing this end is what should make it stop.
        close(descriptor)
        report.ended = .now()
        tally.fill(&report)
        compare(&report)
        report.usage = .current()
        return report
    }

    private mutating func read(_ descriptor: Int32) -> TallyEnding {
        let deadline = uptimeNanoseconds() + UInt64(options.seconds) * 1_000_000_000
        var labDeadline: UInt64?
        var buffer = [UInt8](repeating: 0, count: Self.readBytes)
        while true {
            let now = uptimeNanoseconds()
            guard now < deadline else {
                return .timeLimit
            }
            if labDeadline == nil, TruthFile.exists(at: options.truth) {
                labDeadline = now + lingerNs
            }
            if let labDeadline, now >= labDeadline {
                return .labFinished
            }
            var entry = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            guard poll(&entry, 1, Self.waitMs) > 0 else {
                continue
            }
            let count = buffer.withUnsafeMutableBytes { Darwin.read(descriptor, $0.baseAddress, $0.count) }
            if count < 0, errno == EINTR || errno == EAGAIN {
                continue
            }
            guard count > 0 else {
                return count == 0 ? .streamEnded : .readFailed
            }
            tally.take(buffer[0 ..< count])
            if tally.isRefused {
                return .streamRefused
            }
            if tally.isFull {
                return .packetLimit
            }
        }
    }

    private func compare(_ report: inout TallyReport) {
        let truth: Truth
        do throws(TruthFile.Failure) {
            truth = try TruthFile.read(options.truth)
            report.truth = .read
        } catch {
            report.truth = error == .missing ? .missing : .refused
            // Without the truth no packet is known to be the lab's, so none is written.
            report.sample = tally.held.map { SampleRecord(outcome: .nothingToWrite, notHeld: $0.notHeld) }
            return
        }
        let index = TruthIndex(truth)
        tally.compare(with: index, &report)
        guard let path = options.sample, let held = tally.held else {
            return
        }
        var (record, bytes) = held.sample(index)
        if let bytes {
            do {
                try NewFile.write(bytes, to: path)
            } catch {
                record.outcome = .notWritten
            }
        }
        report.sample = record
    }
}

/// What the command line asked for.
struct TallyOptions: Equatable {
    /// Where the lab will write its truth. Nothing may be there when the tally starts.
    var truth: String
    /// Where to write the sample file, in a scoped run.
    var sample: String?
    var seconds = TallyOptions.mostSeconds
    var packets = TallyOptions.mostPackets
    /// Seconds to go on reading once the truth file is there.
    var linger = 3

    static let mostSeconds = 180
    static let mostPackets = 5_000_000
    static let mostLinger = 30
    /// The longest path taken.
    static let pathLimit = 1024
    static let usage = """
    usage: … | s3-tally --truth <file the lab will write> [--sample <new file>]
                        [--seconds 1-180] [--packets 1-5000000] [--linger 1-30]
    Reads a pcapng capture from its standard input and prints counts as JSON: numbers and fixed names only. It stops
    --linger seconds (3) after the lab's truth file appears, when the capture ends, or at a limit. With --sample it
    also writes the lab's own packets to a new file. Run it as an ordinary user, never with sudo.
    """

    /// Reads the command line strictly: anything unknown, repeated, out of range or left over is a usage error.
    static func parse(_ arguments: [String]) -> TallyOptions? {
        guard arguments.count % 2 == 0 else {
            return nil
        }
        var values: [String: String] = [:]
        for index in stride(from: 0, to: arguments.count, by: 2) {
            guard values.updateValue(arguments[index + 1], forKey: arguments[index]) == nil else {
                return nil
            }
        }
        guard let truth = path(values.removeValue(forKey: "--truth")) else {
            return nil
        }
        var options = TallyOptions(truth: truth)
        if let text = values.removeValue(forKey: "--sample") {
            guard let sample = path(text), sample != truth else {
                return nil
            }
            options.sample = sample
        }
        for (name, limit) in limits {
            guard let text = values.removeValue(forKey: name) else {
                continue
            }
            guard let value = number(text, upTo: limit.most) else {
                return nil
            }
            options[keyPath: limit.place] = value
        }
        return values.isEmpty ? options : nil
    }

    /// The options that are numbers: where each goes, and the most it may be.
    private static var limits: [String: (place: WritableKeyPath<TallyOptions, Int>, most: Int)] {
        [
            "--seconds": (\.seconds, mostSeconds), "--packets": (\.packets, mostPackets),
            "--linger": (\.linger, mostLinger),
        ]
    }

    private static func path(_ text: String?) -> String? {
        text.flatMap { !$0.isEmpty && !$0.hasPrefix("--") && $0.utf8.count <= pathLimit ? $0 : nil }
    }

    private static func number(_ text: String, upTo most: Int) -> Int? {
        guard text.utf8.count <= 7, text.utf8.allSatisfy({ (UInt8(ascii: "0") ... UInt8(ascii: "9")).contains($0) }),
              let value = Int(text), (1 ... most).contains(value)
        else {
            return nil
        }
        return value
    }
}
