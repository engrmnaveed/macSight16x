// SPDX-License-Identifier: Apache-2.0

import Foundation

// Samples are for debug builds: previews and tests. A release build has none.
#if DEBUG

    /// A connection for every state the pane has.
    extension ConnectionSamples {
        // MARK: The hold (B10)

        private static let claudeCode = node(.name("Claude Code"), caption: [.quoted("acme-api")], isActor: true)
        private static let curl = node(.name("curl"), caption: [.words("PID 48213")])
        private static let filesDrop = node(.name("files.drop.example"), caption: [.words("name")])
        private static let filesDropAddress = node(
            .words("203.0.113.77:443"), caption: [.words("address and port")]
        )

        private static func session(_ project: String, _ time: String) -> InspectedFact {
            fact(.session, .quoted(project), .words(" · started \(morning(time))"))
        }

        /// Who made the hold, as demo mode has it: the sample processes have no path and no signature.
        private static let holdWho = [
            fact(.actor, .name("Claude Code"), mark: .agent),
            session("acme-api", "9:12"),
            notKnown(.process),
            fact(.pid, .words("48213")),
            notKnown(.signedBy),
            fact(.parentChain, [
                line(.parentChain, [.words("← "), .quoted("Claude Code"), .words(" 47102")]),
                line(
                    .parentChain, [.words("← "), .name("Terminal"), .words(" 611")],
                    note: [.words("Sight doesn't know what started the last one.")]
                ),
            ]),
        ]

        private static let holdPlace = [
            fact(.host, .name("files.drop.example")),
            fact(.nameFrom, .words("Connection")),
            fact(.addressAndPort, .words("203.0.113.77:443")),
            notKnown(.owner),
            fact(.category, .words("Unrecognized"), mark: .unrecognized),
            fact(
                .firstSeen, .words("New today, \(morning("9:40:07"))"),
                note: [.words("for this agent and for this Mac")]
            ),
        ]

        /// B10's connection at 10:02: held, and kept stopped by the person.
        static let hold = connection(
            1,
            ConnectionPath(
                mark: .agent, actor: claudeCode, process: curl, host: filesDrop, address: filesDropAddress,
                verdict: .stoppedByYou, verdictText: "Stopped by you"
            ),
            text([
                .name("Claude Code"), .words(", through "), .name("curl"), .words(", tried to send 1.2 MB to "),
                .name("files.drop.example"),
                .words(". Sight held the connection and you kept it stopped. Nothing was sent."),
            ]),
            who: holdWho,
            place: holdPlace,
            amount: [
                fact(.sent, .words("0 bytes of 1.2 MB"), note: [.words("The upload never left this Mac.")]),
                fact(.received, .words("0 bytes")),
                fact(.heldFor, .words("24 seconds")),
            ]
        )

        /// The same connection while it waits for an answer.
        static let waiting = connection(
            1,
            ConnectionPath(
                mark: .agent, actor: claudeCode, process: curl, host: filesDrop, address: filesDropAddress,
                verdict: .held, verdictText: "Held"
            ),
            text([
                .name("Claude Code"), .words(", through "), .name("curl"), .words(", tried to send 1.2 MB to "),
                .name("files.drop.example"), .words(". Sight held the connection and is waiting for you."),
            ]),
            who: holdWho,
            place: holdPlace,
            amount: [
                notKnown(.sent, "Not known yet", note: "It tried to send 1.2 MB."),
                notKnown(.received, "Not known yet"),
                fact(.heldFor, .words("12 seconds so far")),
            ]
        )

        // MARK: Each field known, and none

        /// The note under a signature that leads to Apple: the identifier its maker chose, never who signed.
        private static func callsItself(_ identifier: String) -> [Part] {
            [.words("The program calls itself "), .name(identifier), .words(".")]
        }

        /// A connection with every fact known, in scope.
        static let known = connection(
            4,
            ConnectionPath(
                mark: .agent, actor: claudeCode,
                process: node(.name("git-remote-https"), caption: [.words("PID 47988")]),
                host: node(.name("github.com"), caption: [.words("name")]),
                address: node(.words("192.0.2.4:443"), caption: [.words("address and port")]),
                verdict: .inScope, verdictText: "In scope"
            ),
            text([
                .name("Claude Code"), .words(", through "), .name("git-remote-https"),
                .words(", received 4.2 MB from "), .name("GitHub"), .words("."),
            ]),
            who: [
                fact(.actor, .name("Claude Code"), mark: .agent),
                session("acme-api", "9:12"),
                fact(.process, .quoted("/usr/libexec/git-core/git-remote-https")),
                fact(.pid, .words("47988")),
                fact(.signedBy, .words("Apple, as part of macOS"), note: callsItself("com.example.git-remote-https")),
                fact(.parentChain, [
                    line(.parentChain, [.words("← "), .name("zsh"), .words(" 47980")]),
                    line(.parentChain, [.words("← "), .quoted("Claude Code"), .words(" 47102")]),
                    line(.parentChain, [.words("← "), .name("Terminal"), .words(" 611")]),
                ]),
            ],
            place: [
                fact(.host, .name("github.com")),
                fact(.nameFrom, .words("Connection")),
                fact(.addressAndPort, .words("192.0.2.4:443")),
                fact(.owner, .name("GitHub")),
                fact(.category, .words("Code hosting")),
                fact(.firstSeen, [
                    line(
                        .firstSeen, [.words("Yesterday at \(morning("11:02:40"))")],
                        note: [.words("for this agent")]
                    ),
                    line(.firstSeen, [.words("Nov 28 at \(morning("8:15:09"))")], note: [.words("for this Mac")]),
                ]),
            ],
            amount: [fact(.sent, .words("310 KB")), fact(.received, .words("4.2 MB"))]
        )

        /// A connection of which Sight has nothing but that it was there, in a hold that ended with no answer known.
        static let notKnown = connection(
            6,
            ConnectionPath(
                mark: .other,
                actor: node(.words("A program Sight couldn't identify"), isActor: true),
                process: node(.words("Not known"), isKnown: false),
                host: node(.words("Not known"), caption: [.words("name")], isKnown: false),
                address: node(.words("Not known"), caption: [.words("address and port")], isKnown: false),
                verdict: .heldAnswerNotKnown, verdictText: "Held, answer not known"
            ),
            text([
                .words("A program Sight couldn't identify tried to send data to "), .name("GitHub"),
                .words(". Sight held the connection."),
            ]),
            who: [
                fact(.actor, .words("A program Sight couldn't identify")),
                notKnown(.process), notKnown(.pid), notKnown(.signedBy), notKnown(.parentChain),
            ],
            place: [
                notKnown(.host), notKnown(.addressAndPort), notKnown(.owner), notKnown(.category),
                notKnown(.firstSeen, note: "for this program and for this Mac"),
            ],
            amount: [
                notKnown(.sent, note: "Sight doesn't know how much it tried to send."), notKnown(.received),
                notKnown(.heldFor),
            ]
        )

        // MARK: What is hidden, and what is not shown

        /// A bot's connection whose name could not be read, which shows its address and why.
        static let nameHidden = connection(
            7,
            ConnectionPath(
                mark: .bot,
                actor: node(.name("OpenClaw"), isActor: true),
                process: node(.name("node"), caption: [.words("PID 2210")]),
                host: node(.words("Name hidden"), caption: [.words("name")], isKnown: false),
                address: node(.words("198.51.100.23:443"), caption: [.words("address and port")]),
                verdict: .new, verdictText: "New"
            ),
            text([
                .words("New: "), .name("OpenClaw"), .words(", through "), .name("node"),
                .words(", contacted an address Sight doesn't recognize (198.51.100.23) for the first time."),
            ]),
            who: [
                fact(.actor, .name("OpenClaw"), mark: .bot),
                notKnown(.session),
                notKnown(.process),
                fact(.pid, .words("2210")),
                fact(.signedBy, [line(
                    .signedBy, [.words("Not checked")],
                    note: [
                        .words("Its signature names team "), .name("EXAMPLETM1"),
                        .words(", which Sight can't confirm."),
                    ],
                    isKnown: false
                )]),
                fact(.parentChain, .words("← launchd 1")),
            ],
            place: [
                notKnown(.host, "Name hidden", note: nameHiddenWhy),
                fact(.addressAndPort, .words("198.51.100.23:443")),
                notKnown(.owner),
                fact(.category, .words("Unrecognized"), mark: .unrecognized),
                fact(
                    .firstSeen, .words("New today, \(morning("9:41:00"))"),
                    note: [.words("for this bot and for this Mac")]
                ),
            ],
            amount: [fact(.sent, .words("At least 12 KB")), fact(.received, .words("At least 3.4 KB"))]
        )

        /// Another account's connection: whose it is, its address and how much it carried.
        static let anotherAccount = connection(
            8,
            ConnectionPath(
                mark: nil,
                actor: node(.words("Another account on this Mac"), isActor: true),
                process: nil,
                host: node(.words("Name not shown"), caption: [.words("name")], isKnown: false),
                address: node(
                    .words("[2001:db8:85a3::8a2e:370:7334]:443"), caption: [.words("address and port")]
                ),
                verdict: .notDecided, verdictText: "Seen only"
            ),
            text([.words(
                "This connection belongs to another account on this Mac. "
                    + "Sight shows only its address and how much it carried."
            )]),
            who: [fact(.actor, .words("Another account on this Mac"))],
            place: [
                notKnown(
                    .host, "Name not shown", note: "Sight shows another account's connection by its address alone."
                ),
                fact(.addressAndPort, .words("[2001:db8:85a3::8a2e:370:7334]:443")),
                fact(.firstSeen, .words("Seen before"), note: [.words("for this program and for this Mac")]),
            ],
            amount: [fact(.sent, .words("4.1 KB")), fact(.received, .words("88 KB"))]
        )

        /// A connection that stayed on this Mac.
        static let thisMac = connection(
            9,
            ConnectionPath(
                mark: .agent, actor: claudeCode,
                process: node(.name("node"), caption: [.words("PID 48001")]),
                host: node(.words("This Mac"), caption: [.words("name")], isWords: true),
                address: node(.words("127.0.0.1:5432"), caption: [.words("address and port")]),
                verdict: .allowed, verdictText: "Allowed"
            ),
            text([
                .name("Claude Code"), .words(", through "), .name("node"), .words(", sent 61 KB to "),
                .name("PostgreSQL"), .words(" on this Mac and received 47 KB."),
            ]),
            who: [
                fact(.actor, .name("Claude Code"), mark: .agent), session("acme-api", "9:12"), notKnown(.process),
                fact(.pid, .words("48001")), notKnown(.signedBy), notKnown(.parentChain),
            ],
            place: [
                fact(.host, .words("This Mac"), note: [.name("PostgreSQL")]),
                fact(.addressAndPort, .words("127.0.0.1:5432")),
                fact(.category, .words("This Mac only")),
                fact(.firstSeen, .words("Seen before"), note: [.words("for this agent and for this Mac")]),
            ],
            amount: [fact(.sent, .words("61 KB")), fact(.received, .words("47 KB"))]
        )

        // MARK: As long as they come

        static let longHost = "a-very-long-subdomain-label.paypal-com-account-verification-secure-login-update.example"
        static let longAddress = "[2001:db8:85a3:4d5e:1319:8a2e:9370:7334]:65535"
        static let longProgram = "example-tool-with-a-long-name-of-its-own"
        static let longPath = "/Users/Shared/Example Tools/node_modules/a-package-with-a-long-name/dist/bin/run-it"
        static let longProject = "a-project-with-its-name-of-40-characters"
        static let longService = "An Example Package Registry Of Some Size"
        static let longOwner = "An Example Company With A Long Registered Name, Inc."
        /// `longOwner` as the words have it: cut at 40 characters, as every name but a host's is.
        private static let longOwnerCut = "An Example Company With A Long Register\u{2026}"
        /// The programs above it, whose names begin with this and end with a number.
        static let longParent = "example-parent-"

        /// `longHost` as `SightExplain`'s words have it: cut at its head, never inside its registrable domain.
        static let longHostCut = "\u{2026}paypal-com-account-verification-secure-login-update.example"

        /// As long as a connection's names come: a project, a program, a service, a path, a full IPv6 address and a
        /// chain with more above it than is listed. Its host is longer than comes: the view is given `longHostCut`, and
        /// this one shows that it would cut nothing itself.
        static let long = long(host: longHost)

        static func long(host: String) -> InspectedConnection {
            connection(
                10,
                ConnectionPath(
                    mark: .agent,
                    actor: node(.name("Claude Code"), caption: [.quoted(longProject)], isActor: true),
                    process: node(.name(longProgram), caption: [.words("PID 4194303")]),
                    host: node(.name(host), caption: [.words("name")]),
                    address: node(.words(longAddress), caption: [.words("address and port")]),
                    verdict: .stopped, verdictText: "Stopped"
                ),
                text([
                    .name("Claude Code"), .words(", through "), .name(longProgram),
                    .words(", tried to send at least 1.2 MB to "), .name(longService),
                    .words(". Sight held a connection, and it stopped by itself when no one answered."),
                ]),
                who: longWho,
                place: [
                    fact(.host, .name(host)),
                    fact(.nameFrom, .words("Connection")),
                    fact(.addressAndPort, .words(longAddress)),
                    fact(.owner, .name(longOwnerCut)),
                    fact(.category, .words("Package registries")),
                    fact(
                        .firstSeen, .words("Yesterday at \(morning("10:40:07"))"),
                        note: [.words("for this agent and for this Mac")]
                    ),
                ],
                amount: [
                    fact(.sent, .words("At least 999 bytes"), note: [.words("It tried to send at least 1.2 MB.")]),
                    fact(.received, .words("At least 0 bytes")),
                    fact(.heldFor, .words("Less than a second")),
                ]
            )
        }

        private static let longWho = [
            fact(.actor, .name("Claude Code"), mark: .agent),
            session(longProject, "9:12"),
            fact(.process, .quoted(longPath)),
            fact(.pid, .words("4194303")),
            fact(
                .signedBy, .words("Team "), .name("EXAMPLETM1"),
                note: callsItself("com.example.packages-with-a-longer-name\u{2026}")
            ),
            fact(.parentChain, (1 ... 16).map {
                line(.parentChain, [.words("← "), .name("\(longParent)\($0)"), .words(" \(48000 - $0)")])
            } + [line(.parentChain, [.words("and at least 240 more")])]),
        ]

        /// Every state, by the name its preview has.
        static let states: [(name: String, connection: InspectedConnection)] = [
            ("Stopped", hold), ("Held", waiting), ("Every field known", known), ("No field known", notKnown),
            ("Name hidden", nameHidden), ("Another account", anotherAccount), ("This Mac", thisMac), ("Long", long),
        ]

        /// A list with `connection` in it: B10's, where it is one of those five, or a list of that connection alone,
        /// with its actor and its project as the chips.
        static func list(with connection: InspectedConnection) -> ConnectionList {
            let path = connection.path
            let end = path.host.isKnown ? path.host : path.address
            let content: NetworkRow.Content = if !end.isKnown || connection.id == thisMac.id {
                .words
            } else {
                path.host.isKnown ? .host : .address
            }
            let listed = list.items.first { $0.id == connection.id }
            let item = ConnectionListItem(
                id: connection.id,
                time: listed?.time ?? now.addingTimeInterval(-1260),
                remote: end.title,
                remoteContent: content,
                verdict: path.verdict,
                verdictText: path.verdictText
            )
            guard listed != nil else {
                let actor = ConnectionList.Chip(actor: path.mark, text: path.actor.title)
                let project = path.actor.caption.map { ConnectionList.Chip(text: $0) }
                return ConnectionList(chips: [actor] + (project.map { [$0] } ?? []), items: [item], now: now)
            }
            return ConnectionList(
                chips: chips, items: list.items.map { $0.id == item.id ? item : $0 }, now: now
            )
        }

        /// A list that has everything a list can: words, an address and a host of any length, every verdict, another
        /// day, and more than it holds.
        static let everyKind = ConnectionList(
            chips: [
                ConnectionList.Chip(actor: .bot, text: text([.name("OpenClaw")], .caption)),
                ConnectionList.Chip(text: text([.quoted(longProject)], .caption)),
            ],
            items: [
                item(20, secondsAgo: 60, "This Mac", .words, .allowed, "Allowed"),
                item(21, secondsAgo: 120, longAddress, .address, .notDecided, "Seen only"),
                item(22, secondsAgo: 180, longHost, .host, .held, "Held"),
                item(23, secondsAgo: 240, "files.drop.example", .host, .heldAnswerNotKnown, "Held, answer not known"),
                item(24, secondsAgo: 300, "files.drop.example", .host, .stopped, "Stopped"),
                item(25, secondsAgo: 360, "registry.npmjs.org", .host, .noted, "Noted"),
                item(26, secondsAgo: 72000, "registry.npmjs.org"),
            ],
            isCut: true,
            now: now
        )
    }

#endif
