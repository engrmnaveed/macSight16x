// SPDX-License-Identifier: Apache-2.0

import Foundation

/// "What a program can still do": security-privacy §3 as far as it speaks of what 1.0 does, and the half of its §2
/// that a person should know, that a program in the same account can get at the record and at Sight (M6-04).
enum HelpPrograms {
    static func sections(_ facts: HelpFacts) -> [HelpSection] {
        let looks = facts.looks != nil
        return [
            HelpSection(nil, [.text(Words.introduction)]),
            HelpSection(Words.sending, [.text(Words.sendingText, if: looks)]),
            HelpSection(Words.sharing, [.text(Words.sharingText, if: looks)]),
            HelpSection(Words.throughAnother, [.text(Words.throughAnotherText, if: looks)]),
            HelpSection(Words.underAName, [.text(Words.underANameText, if: looks)]),
            HelpSection(Words.quick, [.text(Words.quickText, if: looks)]),
            HelpSection(Words.removing, [.text(Words.removingText, if: looks)]),
            HelpSection(Words.offline, [.text(Words.offlineText)]),
            HelpSection(Words.permitted, [.text(Words.permittedText)]),
            HelpSection(Words.reading, [.text(Words.readingText)]),
        ].compactMap(\.self)
    }
}

private enum Words {
    static let introduction = String(
        localized: """
        Sight shows. It doesn't hold anything back. These are things a program or an agent can do that Sight shows \
        only in part, or not at all.
        """,
        comment: "Help, What a program can still do: the first sentences."
    )

    static let sending = String(
        localized: "Send your data to a place you know",
        comment: "Help, What a program can still do: heading."
    )
    static let sendingText = String(
        localized: """
        Sight can show that a program was connected to an address. It can't tell what was sent, or whether that was \
        what you wanted.
        """,
        comment: "Help, What a program can still do, under “Send your data to a place you know”."
    )

    static let sharing = String(
        localized: "Share an address with something else",
        comment: "Help, What a program can still do: heading."
    )
    static let sharingText = String(
        localized: """
        Many services can be behind one address. Programs that are connected to the same address may be using \
        different services, and Sight can't tell.
        """,
        comment: "Help, What a program can still do, under “Share an address with something else”."
    )

    static let throughAnother = String(
        localized: "Act through another program",
        comment: "Help, What a program can still do: heading."
    )
    static let throughAnotherText = String(
        localized: """
        An agent can use something that has access of its own: a browser that is open already, an app that does what \
        it's asked, or a service on the internet that does the work there. Sight then shows the other program and not \
        the agent, or nothing at all. If the agent itself runs a tool that is signed in to a service, Sight shows \
        that as the agent's, but not what the tool did there.
        """,
        comment: "Help, What a program can still do, under “Act through another program”."
    )

    static let underAName = String(
        localized: "Go under another app's name",
        comment: "Help, What a program can still do: heading."
    )
    static let underANameText = String(
        localized: """
        Some apps can be made to run code that isn't theirs. Sight shows that code's connections as the app's.
        """,
        comment: "Help, What a program can still do, under “Go under another app's name”."
    )

    static let quick = String(
        localized: "Be too quick to place",
        comment: "Help, What a program can still do: heading. To place a program is to say which agent it belongs to."
    )
    static let quickText = String(
        localized: """
        Sight works out who started a program from what is running when it looks. If the one that started it has \
        ended by then, the program can be shown without its agent.
        """,
        comment: "Help, What a program can still do, under “Be too quick to place”."
    )

    static let removing = String(
        localized: "Delete its own file",
        comment: "Help, What a program can still do: heading. The file is the program itself, on disk."
    )
    static let removingText = String(
        localized: """
        If a program deletes its own file before Sight first looks at it, Sight can't tell which program it is. What \
        it was connected to is then not kept, unless a recognized agent started it: it could be a browser. If it \
        deletes the file later, Sight still knows which program it is. But if it then starts a copy of itself, Sight \
        can't tell what that copy is. A running program can also turn into a different one. If that one is made to \
        look the same, Sight can go on showing the first one's name.
        """,
        comment: "Help, What a program can still do, under “Delete its own file”."
    )

    static let offline = String(
        localized: "Do harm without a connection",
        comment: "Help, What a program can still do: heading."
    )
    static let offlineText = String(
        localized: "Deleting files or changing code needs no network. Sight doesn't watch for it.",
        comment: "Help, What a program can still do, under “Do harm without a connection”."
    )

    static let permitted = String(
        localized: "Use what you've let it use",
        comment: "Help, What a program can still do: heading, permissions in macOS."
    )
    static let permittedText = String(
        localized: """
        If you've let an app control your Mac or read your files, Sight doesn't show that it can, or what it does \
        with it.
        """,
        comment: "Help, What a program can still do, under “Use what you've let it use”."
    )

    static let reading = String(
        localized: "Read or change what Sight recorded",
        comment: "Help, What a program can still do: heading."
    )
    static let readingText = String(
        localized: """
        Most programs that run in your account can read what Sight recorded, and can change or delete it. They can \
        also quit Sight.
        """,
        comment: """
        Help, What a program can still do, under “Read or change what Sight recorded”. “Most”: macOS keeps some apps \
        to files of their own.
        """
    )
}
