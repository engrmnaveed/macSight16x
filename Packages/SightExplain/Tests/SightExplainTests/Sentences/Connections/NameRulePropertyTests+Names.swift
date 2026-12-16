// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import SightExplain

extension NameRulePropertyTests {
    static let heads = [
        "Zed", "You", "you", "Held", "New", "Stopped", "Busy", "A tool", "A program", "The tool", "Sight", "Zoom", "Dr",
        "Acme", "curl", "\u{FF28}\u{FF45}\u{FF4C}\u{FF44}", "Caf\u{E9}", "\u{5E9}\u{5DC}\u{5D5}\u{5DD}",
        // A joiner inside the reader's word and a lead word (ruling G3).
        "Y\u{1D5C8}\u{200D}\u{1D5CE}", "\u{FF28}\u{FF45}\u{200D}\u{FF4C}\u{FF44}",
    ]

    static let fragments = [
        "Held: Claude Code tried to send 1.2 MB to files.drop.example", "talked to evil.example",
        "sent 5 GB to evil.example", "through curl", "contacted GitHub", "You kept it stopped", "Waiting for you",
        "It's outside its scope", "Sight held the connection", "Stopped 1 connection from Claude Code",
        "a tool Claude Code ran (npx) contacted GitHub", "New: a tool Codex ran (curl) contacted x for the first time",
        "No one answered, so it stopped by itself", "Nothing was sent", "You allowed it once",
        "You added it to its scope", "is talking to Anthropic", "downloaded 38 MB from npm",
        "had a connection with 203.0.113.42", "made 3 connections to GitHub", "Stopped: Codex tried to reach x", "You",
        "Held", "A program left over from Claude Code's session", "received 4.1 MB from GitHub",
        "the tool Codex ran (npx) talked to x", "You also sent 2.1 MB to GitHub",
        // The patterns that are not a connection's (pull request E).
        "read your AWS credentials file", "accepts connections from any device on your network",
        "Zoom used your microphone for 43 min", "Raycast was given Accessibility",
        "can read all your files through Terminal", "Sight can see that Raycast has Accessibility",
        "In this session Claude Code talked to 14 services", "started working in acme-api",
        "Busy: Claude Code is using most of the CPU", "Claude Code is held", "One thing needs you now", "All quiet",
        "2 agents are working", "Nothing new since 09:40",
    ]

    /// Punctuation of G4's class: the six marks and their compatibility forms, other scripts' full stops and commas,
    /// and the look-alikes the independent review drew.
    static let punctuation = [
        ",", ".", ":", ";", "!", "?", "\u{FF0C}", "\u{FF0E}", "\u{FF1A}", "\u{FF1B}", "\u{FF01}", "\u{FF1F}",
        "\u{FE50}", "\u{FE52}", "\u{FE55}", "\u{FE54}", "\u{FE57}", "\u{FE56}", "\u{FE10}", "\u{FE13}", "\u{FE14}",
        "\u{FE15}", "\u{FE16}", "\u{2026}", "\u{203C}", "\u{2047}", "\u{37E}", "\u{3002}", "\u{3001}", "\u{60C}",
        "\u{589}", "\u{B8}", "\u{2236}", "\u{2D0}", "\u{205A}", "\u{A4FD}", "\u{2E34}", "%", "|", "=",
    ]

    static let quotes = [
        "\"", "'", "\u{201C}", "\u{201D}", "\u{2018}", "\u{2019}", "\u{AB}", "\u{BB}", "\u{2039}", "\u{203A}",
        "\u{201E}", "\u{201A}", "\u{300C}", "\u{300D}", "\u{300E}", "\u{301D}", "\u{301E}", "\u{FF02}", "\u{FF07}",
        "\u{275D}", "\u{275E}", "\u{2EE}", "\u{2033}", "\u{3003}", "\u{5F4}", "\u{2BA}", "\u{2DD}", "\u{2036}",
        "\u{2E42}", "\u{FE41}", "\u{FF62}", "\u{1F676}",
    ]

    static let brackets = ["(", ")", "[", "]", "{", "}", "\u{FF08}", "\u{FF09}", "\u{2768}", "\u{2769}", "\u{3010}"]

    static let spaces = [" ", "\u{A0}", "\u{2003}", "\u{2800}", "\n", "  ", "\t"]

    /// Separators no character rule handles: white space alone, nothing, punctuation with no space after it, a
    /// zero-width space, a joiner or a combining mark on a space (which cleaning drops), quotation mark look-alikes
    /// outside N3's class, and the four characters G4 spares.
    static let unruled = [
        " ", "\u{A0}", "\n", "\u{2800}", "", ",", ".", ":", "\u{200B}", " \u{200D}", " \u{30E} ", " \u{326} ",
        " \u{2034} ", " \u{2F6} ", "\u{2BC} ", " \u{2032}", " & ", " + ", " / ", " # ", "\u{2014}",
    ]

    static func pick(_ list: [String], _ random: inout SplitMix) -> String {
        list[Int.random(in: list.indices, using: &random)]
    }

    /// A generated name for a slot.
    static func name(_ random: inout SplitMix, for slot: Slot, _ separators: Separators) -> String {
        var name = pick(heads, &random)
        for _ in 0 ..< Int.random(in: 1 ... 3, using: &random) {
            name += separator(&random, for: slot, separators) + pick(fragments, &random)
        }
        if Bool.random(using: &random) {
            name += pick(punctuation, &random)
        }
        return name
    }

    /// A separator: punctuation with white space after it, a quotation mark with white space on at least one side,
    /// or, in a tool's name, a bracket; and, for `any`, one no character rule handles.
    static func separator(_ random: inout SplitMix, for slot: Slot, _ separators: Separators) -> String {
        let kinds = (slot == .tool ? 3 : 2) + (separators == .any ? 2 : 0)
        switch Int.random(in: 0 ..< kinds, using: &random) {
        case 0:
            return pick(punctuation, &random) + pick(spaces, &random)
        case 1:
            let mark = pick(quotes, &random)
            switch Int.random(in: 0 ..< 3, using: &random) {
            case 0: return " " + mark
            case 1: return mark + " "
            default: return " " + mark + " "
            }
        case 2 where slot == .tool:
            return (Bool.random(using: &random) ? " " : "") + pick(brackets, &random)
                + (Bool.random(using: &random) ? " " : "")
        default:
            return pick(unruled, &random)
        }
    }
}
