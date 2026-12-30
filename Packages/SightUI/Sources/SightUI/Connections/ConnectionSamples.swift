// SPDX-License-Identifier: Apache-2.0

import Foundation

// Samples are for debug builds: previews and tests. A release build has none.
#if DEBUG

    /// B10's list and pane as the sample day gives them at 10:02 (views.md §15.7), and a connection for every state the
    /// pane has, for previews and the frame checks. Each state is, as a whole value, what the app draws of such a
    /// connection (`ConnectionSamplesTests` in `SightPresentation`, which has both sides); the hosts, addresses and
    /// programs are the copy guide's sample ones and documentation ranges. A name's place comes from how a value is put
    /// together, never from searching its text.
    enum ConnectionSamples {
        /// A part of a text.
        enum Part {
            case words(String)
            /// A name that both readings show as it is.
            case name(String)
            /// A name that the plain reading, which VoiceOver reads, puts in quotation marks (views.md §12.3).
            case quoted(String)

            /// What is drawn.
            var drawn: String {
                switch self {
                case let .words(text), let .name(text), let .quoted(text): text
                }
            }

            var isName: Bool {
                if case .words = self {
                    false
                } else {
                    true
                }
            }
        }

        /// 10:02 on the sample day, in UTC, the fixed formatter's zone.
        static let now = GlanceSamples.now

        // MARK: Putting values together

        /// Words with their names set apart, and what VoiceOver reads of them.
        static func text(_ parts: [Part], _ style: ActivityCellText.Style = .body) -> ActivityCellText {
            var text = "", spoken = ""
            var names: [Range<Int>] = []
            for part in parts {
                let start = text.unicodeScalars.count
                text += part.drawn
                if part.isName {
                    names.append(start ..< text.unicodeScalars.count)
                }
                if case let .quoted(name) = part {
                    spoken += "\u{201C}\(name)\u{201D}"
                } else {
                    spoken += part.drawn
                }
            }
            return ActivityCellText(text: text, names: names, spoken: spoken, style: style)
        }

        /// A line of a fact in the type its kind takes.
        static func line(
            _ kind: InspectedFact.Kind,
            _ parts: [Part],
            note: [Part]? = nil,
            isKnown: Bool = true
        ) -> InspectedFact.Line {
            let style = kind.style(isKnown: isKnown, isName: parts.contains(where: \.isName))
            return InspectedFact.Line(
                text(parts, style), style: style, note: note.map { text($0, .caption) }, isKnown: isKnown
            )
        }

        /// A fact with its label and its "?", from its lines.
        static func fact(
            _ kind: InspectedFact.Kind,
            _ lines: [InspectedFact.Line],
            mark: InspectedFact.Mark? = nil
        ) -> InspectedFact {
            InspectedFact(kind, label: labels[kind] ?? "", lines: lines, mark: mark, help: help[kind])
        }

        /// A fact of one line.
        static func fact(
            _ kind: InspectedFact.Kind,
            _ parts: Part...,
            note: [Part]? = nil,
            mark: InspectedFact.Mark? = nil
        ) -> InspectedFact {
            fact(kind, [line(kind, parts, note: note)], mark: mark)
        }

        /// A fact Sight does not have.
        static func notKnown(
            _ kind: InspectedFact.Kind,
            _ words: String = "Not known",
            note: String? = nil
        ) -> InspectedFact {
            fact(kind, [line(kind, [.words(words)], note: note.map { [.words($0)] }, isKnown: false)])
        }

        /// A node of the path. An address is no name and no words: it is set as a name is, at its own weight.
        static func node(
            _ part: Part,
            caption: [Part]? = nil,
            isActor: Bool = false,
            isWords: Bool = false,
            isKnown: Bool = true
        ) -> ConnectionPath.Node {
            let style = ConnectionPath.Node.style(isActor: isActor, isWords: isWords || !isKnown)
            return ConnectionPath.Node(
                text([part], style), style: style, caption: caption.map { text($0, .caption) }, isKnown: isKnown
            )
        }

        /// A connection's content from its three sections.
        static func connection( // swiftlint:disable:this function_parameter_count
            _ number: Int,
            _ path: ConnectionPath,
            _ summary: ActivityCellText,
            who: [InspectedFact],
            place: [InspectedFact],
            amount: [InspectedFact]
        ) -> InspectedConnection {
            InspectedConnection(
                id: identity(number),
                path: path,
                summary: summary,
                who: InspectedFacts(title: "Who", facts: who),
                place: InspectedFacts(title: "Where", facts: place),
                amount: InspectedFacts(title: "How much", facts: amount),
                closing: "Sight shows who was talking and how much, never what was said."
            )
        }

        /// The identity of a sample connection, by its number.
        static func identity(_ number: Int) -> ConnectionListItem.Identity {
            let tail = String(number)
            let text = "00000000-0000-4000-8000-" + String(repeating: "0", count: max(0, 12 - tail.count)) + tail
            return ConnectionListItem.Identity(UUID(uuidString: text) ?? UUID())
        }

        // MARK: Fixed words, as `SightExplain` has them

        static let labels: [InspectedFact.Kind: String] = [
            .actor: "Actor", .session: "Session", .process: "Process", .pid: "PID", .signedBy: "Signed by",
            .parentChain: "Parent chain", .host: "Host", .nameFrom: "Name from",
            .addressAndPort: "Address and port", .owner: "Owner", .category: "Category", .firstSeen: "First seen",
            .sent: "Sent", .received: "Received", .heldFor: "Held for",
        ]

        static let help: [InspectedFact.Kind: ActivityExplanation] = [
            .process: ActivityExplanation(
                name: "What is a process?",
                text: "A program that is running, shown by the file it was started from."
            ),
            .pid: ActivityExplanation(
                name: "What is a PID?",
                text: "The number macOS gives a program while it runs. Another program can have the same number later."
            ),
            .signedBy: ActivityExplanation(
                name: "What does signed by mean?",
                text: "Who the program's signature names. It shows who made the program, not whether it is safe."
            ),
            .parentChain: ActivityExplanation(
                name: "What is a parent chain?",
                text: "The program that started this one, then the one that started that, and so on."
            ),
            .host: ActivityExplanation(
                name: "What is a host?",
                text: "The name of the computer at the other end. Sight shows only a name tied to the address."
            ),
            .nameFrom: ActivityExplanation(
                name: "How was this name learned?",
                text: "Where Sight read the host's name. Connection means the connection itself carried it."
            ),
            .addressAndPort: ActivityExplanation(
                name: "What are an address and a port?",
                text: "The address is the other computer's number on the network. "
                    + "The port is which of its services was asked for."
            ),
            .owner: ActivityExplanation(
                name: "What is an owner?",
                text: "Who runs the service, from the list of known services that comes with Sight."
            ),
            .firstSeen: ActivityExplanation(
                name: "What does first seen mean?",
                text: "The first time Sight saw a connection to this destination. Sight doesn't know what happened "
                    + "before it was running, and doesn't count the apps on your list of browsers, unless an agent "
                    + "opened them."
            ),
        ]

        static let nameHiddenWhy = "Sight couldn't see which site this connection goes to. "
            + "It can only show the address."

        /// A clock time as the fixed formatter writes it, its day period held by a narrow no-break space.
        static func morning(_ time: String) -> String {
            "\(time)\u{202F}AM"
        }

        // MARK: The list (B10)

        /// An item `secondsAgo` before now.
        static func item(
            _ number: Int,
            secondsAgo: Double,
            _ remote: String,
            _ content: NetworkRow.Content = .host,
            _ verdict: ActivityTableRow.Verdict = .inScope,
            _ verdictText: String = "In scope"
        ) -> ConnectionListItem {
            ConnectionListItem(
                id: identity(number),
                time: now.addingTimeInterval(-secondsAgo),
                remote: text([content == .host ? .name(remote) : .words(remote)], ConnectionListItem.style(content)),
                remoteContent: content,
                verdict: verdict,
                verdictText: verdictText
            )
        }

        static let chips = [
            ConnectionList.Chip(actor: .agent, text: text([.name("Claude Code")], .caption)),
            ConnectionList.Chip(text: text([.quoted("acme-api")], .caption)),
        ]

        /// The five connections B10 lists, the hold at 9:40:07 first.
        static let list = ConnectionList(
            chips: chips,
            items: [
                item(1, secondsAgo: 1313, "files.drop.example", .host, .stoppedByYou, "Stopped by you"),
                item(2, secondsAgo: 1325, "api.anthropic.com"),
                item(3, secondsAgo: 1339, "api.anthropic.com"),
                item(4, secondsAgo: 1842, "github.com"),
                item(5, secondsAgo: 2158, "telemetry.toolchain.example", .host, .new, "New"),
            ],
            now: now
        )
    }

#endif
