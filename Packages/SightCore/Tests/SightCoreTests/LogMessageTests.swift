// SPDX-License-Identifier: Apache-2.0

@testable import SightCore
import Testing

struct LogMessageTests {
    /// One of our own fixed cases, declared public on purpose.
    private enum Phase: String, PubliclyLoggable {
        case starting
    }

    @Test func `a literal with no values is all public`() {
        let message: LogMessage = "Filter started"
        #expect(message.head == "Filter started")
        #expect(message.segments.isEmpty)
        #expect(message.redacted == "Filter started")
    }

    @Test func `interpolated values are private by default`() {
        let host = ObservedString("tracker.example.net")
        let port = 443
        let name = "Code Helper"
        let message: LogMessage = "Flow to \(host) on port \(port) from \(name)"
        #expect(message.head == "Flow to ")
        #expect(message.segments == [
            LogMessage.Segment(value: "tracker.example.net", after: " on port "),
            LogMessage.Segment(value: "443", after: " from "),
            LogMessage.Segment(value: "Code Helper", after: ""),
        ])
        #expect(message.redacted == "Flow to <private> on port <private> from <private>")
    }

    @Test func `observed text is private and keeps its text, not its placeholder`() {
        let path = ObservedString("/Applications/Example.app")
        let message: LogMessage = "Read \(path) and \(path.untrusted)"
        #expect(message.segments.map(\.value) == ["/Applications/Example.app", "/Applications/Example.app"])
        #expect(message.redacted == "Read <private> and <private>")
    }

    @Test func `the explicit public step shows a plain value`() {
        let count = 3
        let ratio = 0.5
        let phase = Phase.starting
        let message: LogMessage = "\(count, privacy: .public) at \(ratio, privacy: .public) \(phase, privacy: .public)"
        #expect(message.head == "3 at 0.5 starting")
        #expect(message.segments.isEmpty)
    }

    @Test func `public values after a private one stay in place`() {
        let host = ObservedString("example.com")
        let message: LogMessage = "Held \(host) after \(2, privacy: .public) tries"
        #expect(message.head == "Held ")
        #expect(message.segments == [LogMessage.Segment(value: "example.com", after: " after 2 tries")])
        #expect(message.redacted == "Held <private> after 2 tries")
    }

    @Test func `a message within the limit is not folded`() {
        let message: LogMessage = "x \(1) a \(2) b"
        for limit in [2, 4] {
            let folded = message.folded(toAtMost: limit)
            #expect(folded.head == message.head)
            #expect(folded.segments == message.segments)
        }
    }

    @Test func `values past the limit are joined into the last one and stay private`() {
        let message: LogMessage = "\(1) a \(2) b \(3) c \(4) d \(5) e \(6) f"
        let folded = message.folded(toAtMost: 4)
        #expect(folded.head == "")
        #expect(folded.segments == [
            LogMessage.Segment(value: "1", after: " a "),
            LogMessage.Segment(value: "2", after: " b "),
            LogMessage.Segment(value: "3", after: " c "),
            LogMessage.Segment(value: "4 d 5 e 6", after: " f"),
        ])
        #expect(folded.redacted == "<private> a <private> b <private> c <private> f")
    }

    @Test func `a limit below one is treated as one`() {
        let message: LogMessage = "x \(1) a \(2) b"
        #expect(message.folded(toAtMost: 0).segments == [LogMessage.Segment(value: "1 a 2", after: " b")])
    }
}
