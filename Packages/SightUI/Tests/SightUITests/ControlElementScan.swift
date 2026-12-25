// SPDX-License-Identifier: Apache-2.0

import Foundation

/// Finds, in the text of Swift sources, a control whose accessibility element is replaced, merged or hidden after it is
/// made: a `Button` with `.accessibilityElement(children: .ignore)` after it is read and cannot be pressed.
///
/// For each such modifier it takes the whole expression the modifier is called on, back to its first word, however many
/// lines and other modifiers stand between, and looks for a control in it. So a control inside a container whose
/// element is replaced is found too, and so is a view of the package, or a function or property of the same file, that
/// holds one. Comments and the text of strings are not read. It knows the spellings below and no other: a view that is
/// first kept in a constant, and a modifier of our own that hides, are for review.
struct ControlElementScan {
    /// One place where a control loses its element.
    struct Finding: Equatable, CustomStringConvertible {
        let file: String
        let line: Int
        let modifier: String
        let control: String

        var description: String {
            "\(file):\(line): \(control) under \(modifier)"
        }
    }

    static let controls = [
        "Button", "Toggle", "Link", "Menu", "Picker", "DisclosureGroup", "NavigationLink", "TextField", "SecureField",
        "TextEditor", "Slider", "Stepper", "DatePicker", "ColorPicker", "ShareLink",
    ]

    private let files: [(name: String, text: [Character])]

    /// The controls and the package's own views that hold one, whichever file they are in.
    private let views: Set<Use>

    init(_ sources: [(name: String, text: String)]) {
        files = sources.map { ($0.name, Self.code(Array($0.text))) }
        let bodies = files.flatMap { Self.declarations(in: $0.text, .type) }
        views = Self.growing(Set(Self.controls.map { Use(name: $0, isCall: true) }), among: bodies)
    }

    /// Every place found, in the order of the files.
    func findings() -> [Finding] {
        files.flatMap { file in
            let parts = Self.declarations(in: file.text, .function) + Self.declarations(in: file.text, .property)
            let known = Self.growing(views, among: parts)
            return Self.replacements(in: file.text).compactMap { modifier, start in
                let receiver = file.text[Self.expressionStart(before: start, in: file.text) ..< start]
                return Self.uses(in: receiver).first { known.contains($0) }.map { use in
                    let line = file.text[..<start].count { $0 == "\n" } + 1
                    return Finding(file: file.name, line: line, modifier: modifier, control: use.name)
                }
            }
        }
    }
}

// MARK: - What holds a control

private extension ControlElementScan {
    /// How a name is used: a view made or a function called, "Button(…)" or "Button {…}", or a property read.
    struct Use: Hashable {
        let name: String
        let isCall: Bool
    }

    /// The declarations that can hold a control, each by its keyword.
    enum Kind: String {
        case type = "struct"
        case function = "func"
        case property = "var"
    }

    /// A declaration with a body: the use that puts it in a view, and the uses in its body.
    struct Declaration {
        let use: Use
        let uses: Set<Use>
    }

    /// The names used in a stretch of code, in order, but for the members of a value ("field.title") and labels
    /// ("title:").
    static func uses(in text: ArraySlice<Character>) -> [Use] {
        text.split { !isWord($0) }.compactMap { word in
            guard word.startIndex == text.startIndex || text[word.startIndex - 1] != "." else { return nil }
            let next = text[word.endIndex...].first { $0 != " " }
            guard next != ":" else { return nil }
            return Use(name: String(word), isCall: next == "(" || next == "{")
        }
    }

    /// A set of uses with every declaration that uses one of them, or that uses such a declaration.
    static func growing(_ start: Set<Use>, among declarations: [Declaration]) -> Set<Use> {
        var known = start
        var count = 0
        while count != known.count {
            count = known.count
            known.formUnion(declarations.filter { !$0.uses.isDisjoint(with: known) }.map(\.use))
        }
        return known
    }

    /// The declarations of a kind that have a body.
    static func declarations(in text: [Character], _ kind: Kind) -> [Declaration] {
        let keyword = Array(kind.rawValue + " ")
        return text.indices.compactMap { place in
            guard text[place] == keyword[0], text[place...].starts(with: keyword),
                  place == 0 || !isWord(text[place - 1])
            else { return nil }
            let name = place + keyword.count
            let end = text[name...].firstIndex { !isWord($0) } ?? text.endIndex
            guard let open = bodyStart(from: end, in: text, isProperty: kind == .property) else { return nil }
            return Declaration(
                use: Use(name: String(text[name ..< end]), isCall: kind != .property),
                uses: Set(uses(in: text[open ..< closing(open, in: text)]))
            )
        }
    }

    /// Where the body of a declaration starts, or nothing when it has none: a property with a value, or one that is
    /// only named, ends before a brace.
    static func bodyStart(from end: Int, in text: [Character], isProperty: Bool) -> Int? {
        var place = end
        while place < text.count, text[place] != "{" {
            if text[place] == "}" || (isProperty && (text[place] == "=" || text[place] == "\n")) {
                return nil
            }
            place = pairs[text[place]] == nil ? place + 1 : closing(place, in: text)
        }
        return place < text.count ? place : nil
    }
}

// MARK: - What replaces an element

private extension ControlElementScan {
    /// The modifiers that put another element in a view's place or hide it, each with the place of its dot.
    static func replacements(in text: [Character]) -> [(modifier: String, start: Int)] {
        text.indices.compactMap { place in
            guard text[place] == ".", place + 1 < text.count else { return nil }
            let end = text[(place + 1)...].firstIndex { !isWord($0) } ?? text.endIndex
            let name = String(text[(place + 1) ..< end])
            let argument = end < text.count && text[end] == "("
                ? String(text[end ..< closing(end, in: text)]).filter { !$0.isWhitespace } : ""
            return replaces(name, argument) ? (".\(name)", place) : nil
        }
    }

    static func replaces(_ name: String, _ argument: String) -> Bool {
        switch name {
        case "accessibilityElement": !argument.contains(".contain")
        case "accessibilityHidden": !argument.contains("false")
        case "accessibilityRemoveTraits": argument.contains(".isButton")
        case "accessibilityRepresentation", "agentsCell": true
        // SwiftUI leaves what nobody can see out of the tree as well.
        case "hidden": argument == "()"
        case "opacity": argument.split { !isWord($0) && $0 != "." }.contains { Double($0) == 0 || $0 == ".zero" }
        default: false
        }
    }
}

// MARK: - Reading Swift

private extension ControlElementScan {
    static let pairs: [Character: Character] = ["(": ")", "[": "]", "{": "}"]

    static func isWord(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || character == "_"
    }

    /// The source with a space for each character of a comment and of a string's text. Lines keep their numbers.
    static func code(_ text: [Character]) -> [Character] {
        var code = text
        var place = 0
        while place < text.count {
            let rest = text[place...]
            var end = place + 1
            if rest.starts(with: "//") {
                end = rest.firstIndex(of: "\n") ?? text.endIndex
            } else if text[place] == "\"" {
                end = stringEnd(place, in: text)
            } else {
                place = end
                continue
            }
            for blank in place ..< end where text[blank] != "\n" {
                code[blank] = " "
            }
            place = end
        }
        return code
    }

    /// Where a string that starts at a place ends, past the quotation marks in its interpolations.
    static func stringEnd(_ start: Int, in text: [Character]) -> Int {
        let mark: [Character] = text[start...].starts(with: "\"\"\"") ? ["\"", "\"", "\""] : ["\""]
        var place = start + mark.count
        while place < text.count, !text[place...].starts(with: mark) {
            if text[place...].starts(with: "\\(") {
                var depth = 0
                repeat {
                    depth += text[place] == "(" ? 1 : text[place] == ")" ? -1 : 0
                    place = text[place] == "\"" ? stringEnd(place, in: text) : place + 1
                } while place < text.count && (depth > 0 || text[place - 1] == "\\")
            } else {
                place += text[place] == "\\" ? 2 : 1
            }
        }
        return min(place + mark.count, text.count)
    }

    /// The place after the bracket that closes the one at a place.
    static func closing(_ open: Int, in text: [Character]) -> Int {
        var depth = 0
        for place in open ..< text.count {
            if pairs[text[place]] != nil {
                depth += 1
            } else if pairs.values.contains(text[place]) {
                depth -= 1
                if depth == 0 {
                    return place + 1
                }
            }
        }
        return text.count
    }

    /// The place of the bracket that the one at a place closes.
    static func opening(_ close: Int, in text: [Character]) -> Int {
        var depth = 0
        for place in stride(from: close, through: 0, by: -1) {
            if pairs.values.contains(text[place]) {
                depth += 1
            } else if pairs[text[place]] != nil {
                depth -= 1
                if depth == 0 {
                    return place
                }
            }
        }
        return 0
    }

    /// Where the expression that a modifier's dot follows starts: back over calls, their closures, the labels of their
    /// closures and the members between them, to the first word.
    static func expressionStart(before dot: Int, in text: [Character]) -> Int {
        func back(from place: Int) -> Int {
            text[..<max(place, 0)].lastIndex { !$0.isWhitespace } ?? -1
        }
        var start = dot
        var place = back(from: dot)
        while place >= 0 {
            if pairs.values.contains(text[place]) {
                start = opening(place, in: text)
                place = back(from: start)
                if place >= 0, text[place] == ":" {
                    // The label of a closure that follows another: "} label: {".
                    let label = back(from: place)
                    let word = text[...max(label, 0)].lastIndex { !isWord($0) } ?? -1
                    place = back(from: word + 1)
                    guard place >= 0, text[place] == "}" else { return start }
                }
            } else if isWord(text[place]) {
                start = (text[...place].lastIndex { !isWord($0) } ?? -1) + 1
                place = back(from: start)
                guard place >= 0, text[place] == "." else { return start }
                place = back(from: place)
            } else {
                return start
            }
        }
        return start
    }
}
