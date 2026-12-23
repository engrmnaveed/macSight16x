// SPDX-License-Identifier: Apache-2.0

import Foundation
@testable import S1Lab

/// Session 3 of the runbook (README.md), read as text: its steps, and in each step what is the agent's and what is the
/// owner's. `problems` says where the text breaks a rule the session was agreed on; it reads the words only, so it
/// holds the runbook's shape and not whether a step is right.
struct Runbook {
    /// Whose a line is: the part it stands in starts with **The agent** or with **Yours:**.
    enum Part {
        case agent, yours, neither
    }

    struct Line {
        var part: Part
        var text: String
    }

    /// What stands under one `###` heading.
    struct Section {
        var title: String
        var lines: [Line] = []

        /// The step's number, `3.6` for example; nil for a section that is not a step.
        var step: String? {
            title.wholeMatch(of: /(3\.[0-9]+) .*/).map { String($0.output.1) }
        }

        /// The words in the title's last parentheses, which name who does the step.
        var who: String {
            title.wholeMatch(of: /.*\((.*)\)/).map { String($0.output.1) } ?? ""
        }

        func text(_ part: Part) -> String {
            lines.filter { $0.part == part }.map(\.text).joined(separator: "\n")
        }
    }

    static let steps = (0 ... 10).map { "3.\($0)" }
    /// What only the owner types, or does with a hand of their own: these stand in no other part.
    static let ownersOnly = ["sudo", " ps -", "`ps -", "System Settings →", "Apple menu →"]
    /// The words the results may hold.
    static let resultWords: Set<String> = [
        "asked", "done", "gone", "no", "notStarted", "other", "ranPastItsBound", "refused", "same", "skipped",
        "started", "stopped", "there", "wentRound", "yes",
    ]
    /// What else may stand as code in the agent's parts, beside the names, the functions of `numbers.sh`, the lab's
    /// commands, its reports and numbers: the two commands that only read, what a command prints, the places the agent
    /// puts things, and a few short names.
    static let agentsOwn: Set<String> = [
        "sw_vers", "fdesetup status", "OK", "No such xattr", "No such process", "Operation not permitted",
        "/Applications", "/Applications/16x Sight.app", "~/Downloads/S1", "~/S1-lab", "~/S1-results/session-3/out",
        "numbers.sh", "out", "--remote", "nq", "rr",
    ]

    let sections: [Section]
    let text: String

    /// The functions `numbers.sh` makes.
    var functions: Set<String> {
        Set(text.matches(of: /\n([a-z]+)\(\) +\{/).map { String($0.output.1) })
    }

    /// The session's text out of the whole file, or nil when its heading, or the next one, is not there.
    init?(readme: String) {
        guard let start = readme.range(of: "\n## Session 3 (test Mac)\n"),
              let end = readme.range(of: "\n## ", range: start.upperBound ..< readme.endIndex)
        else {
            return nil
        }
        text = String(readme[start.upperBound ..< end.lowerBound])
        var sections = [Section(title: "")]
        var part = Part.neither
        for line in text.components(separatedBy: "\n") {
            if line.hasPrefix("### ") {
                sections.append(Section(title: String(line.dropFirst(4))))
                part = .neither
                continue
            }
            if line.hasPrefix("**The agent") {
                part = .agent
            } else if line.hasPrefix("**Yours:**") {
                part = .yours
            }
            sections[sections.count - 1].lines.append(Line(part: part, text: line))
        }
        self.sections = sections
    }

    /// Every rule the text breaks, in words. `known` holds the fixed names a report, the host or the lab can show;
    /// `build` is the build script's text, whose answers step 3.0 quotes.
    func problems(known: Set<String>, build: String) -> [String] {
        let words = known.union(functions).union(Self.resultWords)
        return stepProblems() + ownersProblems() + agentsProblems(words: words) + minutesProblems() + commandProblems()
            + nameProblems(words: words) + keyProblems(known: known) + quoteProblems(build: build)
            + heldProblems() + drillProblems() + blockProblems() + waitProblems()
    }

    // MARK: who does what

    private func stepProblems() -> [String] {
        var found: [String] = []
        if sections.compactMap(\.step) != Self.steps {
            found.append("the steps are not 3.0 to 3.10, each once and in order")
        }
        for number in text.matches(of: /\b3\.[0-9]+/).map({ String($0.output) }) where !Self.steps.contains(number) {
            found.append("\(number) is named and is no step")
        }
        for section in sections {
            guard let step = section.step else {
                continue
            }
            let isYours = section.who.contains("yours")
            let isAgents = section.who.contains("agent")
            if !isYours, !isAgents {
                found.append("\(step) does not say who does it")
            }
            if isYours == section.text(.yours).isEmpty {
                found.append("\(step): its title and its **Yours:** part do not agree")
            }
            if isAgents == section.text(.agent).isEmpty {
                found.append("\(step): its title and its agent's part do not agree")
            }
        }
        return found
    }

    /// An agent's step holds nothing only the owner may do, and each part of the owner's says what it is, why it is
    /// theirs and what waits on it, before any command.
    private func ownersProblems() -> [String] {
        var found: [String] = []
        for section in sections {
            for line in section.lines where line.part != .yours {
                for word in Self.ownersOnly where line.text.contains(word) {
                    found.append("\(section.title): \(word) stands outside a **Yours:** part")
                }
            }
            for line in section.lines where line.text.hasPrefix("**Yours:**") {
                let paragraph = line.text.dropFirst("**Yours:**".count)
                guard let why = paragraph.range(of: "Why yours: "),
                      let waiting = paragraph.range(of: "Waiting on it: "), why.upperBound < waiting.lowerBound
                else {
                    found.append("\(section.title): a **Yours:** part does not say why, and then what waits on it")
                    continue
                }
                let what = paragraph[..<why.lowerBound]
                if what.contains("`sudo") || what.split(separator: " ").count < 5 {
                    found.append("\(section.title): a **Yours:** part does not start with what it is")
                }
            }
        }
        return found
    }

    /// What stands as code in the agent's parts is on a fixed list, so a command nobody listed is noticed, whatever it
    /// is. A block of code, which that list does not read, stands in none of them, and neither does a password.
    private func agentsProblems(words: Set<String>) -> [String] {
        var found: [String] = []
        let agents = sections.map { $0.text(.agent) }.joined(separator: "\n")
        if agents.contains("```") {
            found.append("a block of code stands in an agent's part")
        }
        if agents.localizedCaseInsensitiveContains("password") {
            found.append("an agent's part speaks of a password")
        }
        for code in agents.matches(of: /`([^`\n]+)`/) {
            let text = String(code.output.1)
            // A command of the lab's is read whole by `commandProblems`.
            let isPlace = text.hasPrefix("$LAB ") || text.wholeMatch(of: /\$OUT\/lab-[a-z-]+\.json/) != nil
            let isNumber = text.allSatisfy(\.isNumber)
            // A function of `numbers.sh` with the lab's report it reads.
            let isQuestion = text.wholeMatch(of: /([a-z]+) lab-[A-Za-z0-9-]+\.json/)
                .map { functions.contains(String($0.output.1)) } ?? false
            if !isPlace, !isNumber, !isQuestion, !words.contains(text), !Self.agentsOwn.contains(text) {
                found.append("not on the list of what the agent runs, reads or writes: \(text)")
            }
        }
        return found
    }

    /// The table of the owner's steps lists each of them once, and its minutes come to the time stated above it.
    private func minutesProblems() -> [String] {
        guard let asked = sections.first(where: { $0.title == "What is asked of you" }) else {
            return ["the session does not start with what is asked of the owner"]
        }
        let rows = asked.lines.compactMap { $0.text.wholeMatch(of: /\| (3\.[0-9]+) \| .* \| (.*) \|/)?.output }
        var found: [String] = []
        if rows.map({ String($0.1) }) != sections.filter({ $0.who.contains("yours") }).compactMap(\.step) {
            found.append("the table of the owner's steps is not the list of them")
        }
        let stated = asked.text(.neither).firstMatch(of: /\*\*About ([0-9]+) minutes of your hands/)
        if stated.flatMap({ Int($0.output.1) }) != rows.compactMap({ Int($0.2) }).reduce(0, +) {
            found.append("the owner's minutes do not come to the time stated")
        }
        return found
    }

    // MARK: commands, names and quotes

    /// Every command of the lab's is one the lab takes, writes a report of its own, and shares the lab's port with no
    /// other in the same row of a table, unless the row runs them one after the other.
    private func commandProblems() -> [String] {
        var found: [String] = []
        var files: Set<String> = []
        for line in sections.flatMap(\.lines) {
            var onPort = 0
            for command in line.text.matches(of: /\$LAB ([^`]*)/) {
                let halves = command.output.1.components(separatedBy: " > $OUT/")
                let words = halves[0].split(separator: " ").map { String($0) }
                if Arguments.parse(words) == nil {
                    found.append("the lab does not take: \(halves[0])")
                }
                if halves.count != 2 || !files.insert(halves[1]).inserted {
                    found.append("no report of its own: \(halves[0])")
                } else if halves[1].wholeMatch(of: /lab-[A-Za-z0-9-]+\.json/) == nil {
                    found.append("more than a file's name follows a command of the lab's: \(halves[1])")
                }
                onPort += words.contains("--remote") || words.first == "nq" ? 0 : 1
            }
            if onPort > 1 {
                found.append("two commands that take the lab's port run together: \(line.text.prefix(20))")
            }
        }
        if files.isEmpty {
            found.append("no command of the lab's was found")
        }
        return found
    }

    /// Every name in the text is one the reports, the host or the lab has, a function of `numbers.sh`, or a word of the
    /// results; and every function of `numbers.sh` is used.
    private func nameProblems(words: Set<String>) -> [String] {
        let names = text.matches(of: /`([a-z]+[A-Z0-9][A-Za-z0-9]*)`/).map { String($0.output.1) }
        let spoken = text.matches(of: /\b[a-z]+\b/).map(\.output)
        let unused = functions.sorted().filter { function in spoken.count { $0 == function } < 2 }
        return (functions.isEmpty ? ["no function was found"] : [])
            + names.filter { !words.contains($0) }.map { "no such name: \($0)" }
            + unused.map { "\($0) is made and not used" }
    }

    /// Every field that `jq` is asked for is one a report has. The questions stand in quotes; the entitlements' names
    /// in one of them are Apple's.
    private func keyProblems(known: Set<String>) -> [String] {
        let questions = text.matches(of: /(?:jq|jq -c|snapshot) (?:"[^']*"|'[^']*')/).map { String($0.output) }
        let keys = questions.map { $0.replacing(/"com\.apple[^"]*"/, with: "") }
            .flatMap { $0.matches(of: /\.([a-z][A-Za-z]+)/).map { String($0.output.1) } }
        return (keys.isEmpty ? ["no question to a report was found"] : [])
            + keys.filter { !known.contains($0) }.map { "no such key: \($0)" }
    }

    private func quoteProblems(build: String) -> [String] {
        let quotes = text.matches(of: /\n   - ("[^"\n]+")/).map { String($0.output.1) }
        return (quotes.isEmpty ? ["no answer of the build's is quoted"] : [])
            + quotes.filter { !build.contains($0) }.map { "the build has no answer \($0)" }
    }
}
