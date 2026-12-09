// SPDX-License-Identifier: Apache-2.0

// Generates SightUI's design token code and asset catalog from the design system's tokens.
//
//     Scripts/gen-tokens                 write the generated files
//     Scripts/gen-tokens --check         exit 1 if the generated files do not match tokens.json; write nothing
//     Scripts/gen-tokens --tokens FILE   read FILE (a path from the repository root) instead of tokens.json
//
// Reads docs/design/design-system/tokens.json and writes Packages/SightUI/Sources/SightUI/Generated/: Swift
// constants for colors, type styles, spacing, radius, sizes and strokes, and Tokens.xcassets with a color set per
// color token. Anything else in that folder is removed.
//
// - `{name}` aliases are resolved, chains included. An unknown alias or a cycle is an error that names the token.
// - An `increaseContrast` entry gives a color high-contrast variants. An alias there names the other token's
//   standard value. A color without an entry keeps its standard value when Increase Contrast is on.
// - Every text from tokens.json that reaches a generated file is checked against a strict rule first, and the
//   generator stops with an error that names the token when one fails. Error messages escape what they quote.
// - The same tokens.json always gives byte-identical files: JSON order, no dates, no absolute paths.
// - Names follow the rule in docs/design/design-system/README.md §11.
//
// Run from the repository root; Scripts/gen-tokens does that. Uses Foundation only.

// `swift` runs a script from a single file, so this one is longer than SwiftLint's file length limit.
// swiftlint:disable file_length

import Foundation

let tokensPath = "docs/design/design-system/tokens.json"
let outputPath = "Packages/SightUI/Sources/SightUI/Generated"

// MARK: - tokens.json

struct TokenFile: Decodable {
    let color: ColorGroup
    let type: TypeGroup
    let spacing: DimensionGroup
    let radius: DimensionGroup
    let size: DimensionGroup
    let stroke: DimensionGroup
    let increaseContrast: IncreaseContrastGroup?
}

struct ColorGroup: Decodable {
    struct Theme: Decodable { let id: String }
    let themes: [Theme]
    let tokens: [ColorEntry]
}

struct IncreaseContrastGroup: Decodable {
    let tokens: [ColorEntry]
}

protocol Named {
    var name: String { get }
}

/// A color token: one string for every theme, or one per theme. Each string is a hex color or an alias.
struct ColorEntry: Decodable, Named {
    enum Value: Decodable {
        case same(String)
        case perTheme([String: String])

        init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            if let string = try? container.decode(String.self) {
                self = .same(string)
            } else {
                self = try .perTheme(container.decode([String: String].self))
            }
        }

        func string(for theme: String) -> String? {
            switch self {
            case let .same(string): string
            case let .perTheme(values): values[theme]
            }
        }
    }

    let name: String
    let value: Value
    let usage: String?
}

struct TypeGroup: Decodable {
    struct StyleGroup: Decodable {
        let name: String
        let family: String
        let styles: [Style]
    }

    struct Style: Decodable {
        let name: String
        let fontSize: String
        let lineHeight: String
        let fontWeight: Int
    }

    let families: [String: String]
    let groups: [StyleGroup]
}

struct DimensionGroup: Decodable {
    let tokens: [DimensionEntry]
}

struct DimensionEntry: Decodable, Named {
    let name: String
    let value: String
    let usage: String?
}

// MARK: - Resolved tokens

// Every string in these types that comes from tokens.json is checked before it gets here, because it is written
// into Swift source, a doc comment, JSON or a file name: names by `swiftNames`, usage texts by `checkedUsage`, group
// names by `checkGroupName`, families against TypeStyle.Family, colors by `RGBA(hex:)`, lengths by `pixels`.

struct TokenError: Error {
    let message: String

    /// Messages quote text from tokens.json, so any character that is not printable is shown as `\u{…}`.
    init(message: String) {
        self.message = message.unicodeScalars.map { scalar in
            isPrintable(scalar) ? String(scalar) : "\\u{\(String(scalar.value, radix: 16, uppercase: true))}"
        }.joined()
    }
}

/// A letter, mark, number, punctuation mark, symbol or the space. Not a line break, tab, other control or format
/// character (bidirectional overrides among them), other kind of space, private-use or unassigned code point.
func isPrintable(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.properties.generalCategory {
    case .control, .format, .surrogate, .privateUse, .unassigned, .lineSeparator, .paragraphSeparator: false
    case .spaceSeparator: scalar == " "
    default: true
    }
}

/// An sRGB color with 8-bit components.
struct RGBA: Equatable {
    let rgb: UInt32
    let alpha: UInt8

    /// Parses `#RRGGBB` or `#RRGGBBAA`.
    init?(hex: String) {
        let digits = hex.dropFirst()
        guard hex.hasPrefix("#"), [6, 8].contains(digits.count), digits.allSatisfy(\.isHexDigit),
              let value = UInt32(digits, radix: 16)
        else { return nil }
        rgb = digits.count == 6 ? value : value >> 8
        alpha = digits.count == 6 ? 0xFF : UInt8(value & 0xFF)
    }
}

struct ThemeColors: Equatable {
    let light: RGBA
    let dark: RGBA
}

struct ColorToken {
    let name, swiftName: String
    let usage: String?
    let standard: ThemeColors
    let increaseContrast: ThemeColors?
}

struct TypeToken {
    let name, swiftName, group, family, size, lineHeight, weight: String
}

struct DimensionToken {
    let name, swiftName, value: String
    let usage: String?
}

struct Tokens {
    let colors: [ColorToken]
    let types: [TypeToken]
    let dimensions: [(kind: String, tokens: [DimensionToken])]
}

// MARK: - Resolution

/// The token name inside `{name}`, or nil when the value is not an alias.
func aliasTarget(_ value: String) -> String? {
    guard value.count > 2, value.hasPrefix("{"), value.hasSuffix("}") else { return nil }
    return String(value.dropFirst().dropLast())
}

/// Follows aliases from `value` to a literal. `chain` holds the tokens already visited, to find cycles. A color
/// passes its `theme`, which errors name.
func followAliases(
    _ value: String,
    owner: String,
    kind: String,
    chain: [String],
    theme: String? = nil,
    lookup: (String) -> String?
) throws -> String {
    var value = value, holder = owner, chain = chain
    let inTheme = theme.map { " in the \($0) theme" } ?? ""
    while let target = aliasTarget(value) {
        guard let next = lookup(target) else {
            throw TokenError(message: "\(holder): unknown alias {\(target)}\(inTheme)")
        }
        if chain.contains(target) {
            let cycle = (chain + [target]).joined(separator: " → ")
            throw TokenError(message: "\(kind) \(chain.first ?? target): alias cycle \(cycle)\(inTheme)")
        }
        chain.append(target)
        holder = "\(kind) \(target)"
        value = next
    }
    return value
}

/// Indexes tokens by name; a name used twice is an error.
func index<Entry: Named>(_ entries: [Entry], kind: String) throws -> [String: Entry] {
    var result: [String: Entry] = [:]
    for entry in entries {
        guard result[entry.name] == nil else { throw TokenError(message: "\(kind) \(entry.name) appears twice") }
        result[entry.name] = entry
    }
    return result
}

let swiftKeywords: Set = [
    "all", "as", "associatedtype", "await", "break", "case", "catch", "class", "continue", "default", "defer",
    "deinit", "do", "else", "enum", "extension", "fallthrough", "false", "fileprivate", "for", "func", "guard", "if",
    "import", "in", "init", "inout", "internal", "is", "let", "nil", "open", "operator", "precedencegroup", "private",
    "protocol", "public", "repeat", "rethrows", "return", "self", "static", "struct", "subscript", "super", "switch",
    "throw", "throws", "true", "try", "typealias", "var", "where", "while",
]

/// The longest token name. It keeps every generated line within the line length limit.
let nameLimit = 32

/// The Swift name of each token (README §11): lower camel case, split at `-`, with `.` written as `_`.
///
/// This is also the check that makes a token name safe to write into Swift source, JSON and a file name.
func swiftNames(_ names: [String], kind: String, allowDot: Bool) throws -> [String: String] {
    var result: [String: String] = [:], owners: [String: String] = [:]
    for name in names {
        let parts = name.split(separator: "-", omittingEmptySubsequences: false)
        let swiftName = parts.enumerated().map { index, part in
            let text = part.replacingOccurrences(of: ".", with: "_")
            return index == 0 ? text : text.prefix(1).uppercased() + text.dropFirst()
        }.joined()
        let valid = parts.allSatisfy { isNamePart($0, allowDot: allowDot) } && name.count <= nameLimit
        guard valid, parts[0].first?.isLetter == true, !swiftKeywords.contains(swiftName) else {
            let dot = allowDot ? ", and . between digits" : ""
            throw TokenError(
                message: "\(kind) \(name): a name is lowercase letters and digits joined by -\(dot), "
                    + "starts with a letter, has at most \(nameLimit) characters, and is not a Swift keyword or `all`"
            )
        }
        if let other = owners[swiftName] {
            throw TokenError(message: "\(kind) \(name): its Swift name \(swiftName) is also the name of \(other)")
        }
        owners[swiftName] = name
        result[name] = swiftName
    }
    return result
}

func isNamePart(_ part: Substring, allowDot: Bool) -> Bool {
    let characters = Array(part)
    return !characters.isEmpty && characters.indices.allSatisfy { index in
        let character = characters[index]
        if character.isASCII, character.isLowercase || character.isNumber {
            return true
        }
        let between = index > 0 && index < characters.count - 1
        return allowDot && character == "." && between && characters[index - 1].isNumber
            && characters[index + 1].isASCII && characters[index + 1].isNumber
    }
}

/// Checks a `usage` text, which goes into a doc comment: one line of printable characters (see `isPrintable`).
func checkedUsage(_ text: String?, owner: String) throws -> String? {
    guard let text else { return nil }
    guard text.unicodeScalars.allSatisfy(isPrintable), text.contains(where: { $0 != " " }) else {
        throw TokenError(
            message: "\(owner): its usage must be one line of printable text, "
                + "with no line breaks, tabs or other control or format characters"
        )
    }
    return text
}

/// Checks a type group's name, which goes into a doc comment: words of ASCII letters and digits joined by single
/// spaces or `-`, starting with a letter.
func checkGroupName(_ name: String) throws {
    let words = name.split(omittingEmptySubsequences: false) { $0 == " " || $0 == "-" }
    let isWord: (Substring) -> Bool = { !$0.isEmpty && $0.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } }
    guard words.allSatisfy(isWord), name.first?.isLetter == true, name.count <= nameLimit else {
        throw TokenError(
            message: "type group \(name): a group name is words of ASCII letters and digits joined by single "
                + "spaces or -, starts with a letter, and has at most \(nameLimit) characters"
        )
    }
}

/// The number in a length such as `12px` or `0.5px`, as written, or nil.
func pixels(_ value: String) -> String? {
    guard value.hasSuffix("px") else { return nil }
    let number = value.dropLast(2)
    let parts = number.split(separator: ".", omittingEmptySubsequences: false)
    let isDigits: (Substring) -> Bool = { !$0.isEmpty && $0.allSatisfy { $0.isASCII && $0.isNumber } }
    guard parts.count <= 2, parts.allSatisfy(isDigits), parts[0] == "0" || !parts[0].hasPrefix("0"),
          parts.count == 1 || !parts[1].hasSuffix("0")
    else { return nil }
    return String(number)
}

/// Checks that a value names only known themes and, when `complete`, gives every theme.
func checkThemes(of entry: ColorEntry, label: String, themes: [String], complete: Bool) throws {
    guard case let .perTheme(values) = entry.value else { return }
    if let unknown = values.keys.sorted().first(where: { !themes.contains($0) }) {
        throw TokenError(message: "\(label) \(entry.name): there is no theme \(unknown)")
    }
    if complete, let missing = themes.first(where: { values[$0] == nil }) {
        throw TokenError(message: "\(label) \(entry.name): there is no \(missing) value")
    }
}

func resolveColors(_ group: ColorGroup, increaseContrast: [ColorEntry]) throws -> [ColorToken] {
    let themes = group.themes.map(\.id)
    guard themes == ["light", "dark"] else {
        throw TokenError(message: "color.themes must be light, then dark: the Swift types have those two only")
    }
    let entries = try index(group.tokens, kind: "color token")
    let contrast = try index(increaseContrast, kind: "increaseContrast entry")
    for entry in group.tokens {
        try checkThemes(of: entry, label: "color token", themes: themes, complete: true)
    }
    for entry in increaseContrast {
        try checkThemes(of: entry, label: "increaseContrast entry", themes: themes, complete: false)
    }
    if let stray = increaseContrast.first(where: { entries[$0.name] == nil }) {
        throw TokenError(message: "increaseContrast entry \(stray.name): there is no color token by that name")
    }
    let names = try swiftNames(group.tokens.map(\.name), kind: "color token", allowDot: false)
    return try group.tokens.map { entry in
        func resolve(_ value: String?, _ owner: String, _ chain: [String], _ theme: String) throws -> RGBA {
            let literal = try followAliases(
                value ?? "", owner: owner, kind: "color token", chain: chain, theme: theme
            ) { entries[$0]?.value.string(for: theme) }
            guard let color = RGBA(hex: literal) else {
                throw TokenError(message: "\(owner): the \(theme) value \"\(literal)\" is not #RRGGBB or #RRGGBBAA")
            }
            return color
        }
        let owner = "color token \(entry.name)", chain = [entry.name]
        let standard = try ThemeColors(
            light: resolve(entry.value.string(for: "light"), owner, chain, "light"),
            dark: resolve(entry.value.string(for: "dark"), owner, chain, "dark")
        )
        let override = try contrast[entry.name].map { contrast in
            let owner = "increaseContrast entry \(entry.name)"
            let light = contrast.value.string(for: "light"), dark = contrast.value.string(for: "dark")
            return try ThemeColors(
                light: light.map { try resolve($0, owner, [], "light") } ?? standard.light,
                dark: dark.map { try resolve($0, owner, [], "dark") } ?? standard.dark
            )
        }
        return try ColorToken(
            name: entry.name, swiftName: names[entry.name] ?? "", usage: checkedUsage(entry.usage, owner: owner),
            standard: standard, increaseContrast: override
        )
    }
}

func resolveLength(_ value: String, owner: String, chain: [String], in entries: [String: DimensionEntry]) throws
    -> String
{
    let literal = try followAliases(value, owner: owner, kind: "token", chain: chain) { entries[$0]?.value }
    guard let number = pixels(literal) else {
        throw TokenError(message: "\(owner): \"\(literal)\" is not a length in px, such as 12px or 0.5px")
    }
    return number
}

let weightNames = [
    100: "ultraLight", 200: "thin", 300: "light", 400: "regular", 500: "medium",
    600: "semibold", 700: "bold", 800: "heavy", 900: "black",
]

func resolve(_ file: TokenFile) throws -> Tokens {
    let colors = try resolveColors(file.color, increaseContrast: file.increaseContrast?.tokens ?? [])
    let groups = [("spacing", file.spacing), ("radius", file.radius), ("size", file.size), ("stroke", file.stroke)]
    let lengths = try index(groups.flatMap(\.1.tokens), kind: "token")
    let dimensions = try groups.map { kind, group in
        let names = try swiftNames(group.tokens.map(\.name), kind: "\(kind) token", allowDot: true)
        return try (kind, group.tokens.map { entry in
            let value = try resolveLength(entry.value, owner: "token \(entry.name)", chain: [entry.name], in: lengths)
            return try DimensionToken(
                name: entry.name,
                swiftName: names[entry.name] ?? "",
                value: value,
                usage: checkedUsage(entry.usage, owner: "\(kind) token \(entry.name)")
            )
        })
    }
    for group in file.type.groups {
        try checkGroupName(group.name)
    }
    let styles = file.type.groups.flatMap { group in group.styles.map { (group, $0) } }
    let names = try swiftNames(styles.map(\.1.name), kind: "type style", allowDot: false)
    let types = try styles.map { group, style in
        let owner = "type style \(style.name)"
        guard file.type.families[group.family] != nil, ["sans", "mono"].contains(group.family) else {
            throw TokenError(
                message: "\(owner): family \(group.family) must be in type.families and in TypeStyle.Family"
            )
        }
        guard let weight = weightNames[style.fontWeight] else {
            throw TokenError(
                message: "\(owner): font weight \(style.fontWeight) is not a multiple of 100 from 100 to 900"
            )
        }
        return try TypeToken(
            name: style.name, swiftName: names[style.name] ?? "", group: group.name, family: group.family,
            size: resolveLength(style.fontSize, owner: owner, chain: [], in: lengths),
            lineHeight: resolveLength(style.lineHeight, owner: owner, chain: [], in: lengths), weight: weight
        )
    }
    return Tokens(colors: colors, types: types, dimensions: dimensions)
}

// MARK: - Swift files

let swiftHeader = [
    "// SPDX-License-Identifier: Apache-2.0",
    "",
    "// Generated by Scripts/gen-tokens from \(tokensPath).",
    "// Do not edit this file: change tokens.json, then run Scripts/gen-tokens.",
    "",
]

/// Wraps `text` into doc comment lines that stay within the line length limit.
func docComment(_ text: String) -> [String] {
    var lines: [String] = [], line = ""
    for word in text.split(whereSeparator: \.isWhitespace) {
        if line.isEmpty {
            line = String(word)
        } else if line.count + 1 + word.count <= 108 {
            line += " \(word)"
        } else {
            lines.append(line)
            line = String(word)
        }
    }
    return (lines + [line]).map { "    /// \($0)" }
}

/// A Swift file holding one declaration, with its members separated by blank lines.
func swiftFile(imports: [String], declaration: [String], members: [[String]]) -> String {
    let body = members.enumerated().flatMap { $0 == 0 ? $1 : [""] + $1 }
    return (swiftHeader + imports.map { "import \($0)" } + (imports.isEmpty ? [] : [""]) + declaration + body + ["}"])
        .joined(separator: "\n") + "\n"
}

/// `static let name = Type(` with one argument per line.
func constant(_ declaration: String, _ type: String, _ arguments: [String]) -> [String] {
    ["    \(declaration) = \(type)("] + arguments.enumerated().map { index, argument in
        "        \(argument)\(index < arguments.count - 1 ? "," : "")"
    } + ["    )"]
}

/// The `all` list of a token kind.
func allList(_ declaration: String, _ items: [String], doc: String) -> [String] {
    ["    /// \(doc)", "    \(declaration) = ["] + items.map { "        \($0)," } + ["    ]"]
}

func literal(_ color: RGBA) -> String {
    let rgb = String(format: "0x%06X", color.rgb), alpha = String(format: "0x%02X", color.alpha)
    return color.alpha == 0xFF ? "SRGBColor(rgb: \(rgb))" : "SRGBColor(rgb: \(rgb), alpha: \(alpha))"
}

func colorFiles(_ colors: [ColorToken]) -> [String: String] {
    let values = colors.map { color in
        var arguments = [
            "name: \"\(color.name)\"", "light: \(literal(color.standard.light))",
            "dark: \(literal(color.standard.dark))",
        ]
        if let contrast = color.increaseContrast {
            arguments += [
                "increaseContrastLight: \(literal(contrast.light))", "increaseContrastDark: \(literal(contrast.dark))",
            ]
        }
        return ["    /// `\(color.name)` in each theme."] + constant(
            "static let \(color.swiftName)",
            "ColorToken",
            arguments
        )
    }
    let all = allList(
        "static let all: [ColorToken]",
        colors.map(\.swiftName),
        doc: "Every color token, in the order of tokens.json."
    )
    let colorConstants = colors.map { color in
        docComment(color.usage ?? "The `\(color.name)` color token.")
            + ["    public static let \(color.swiftName) = ColorToken.\(color.swiftName).color"]
    }
    return [
        "ColorToken+Tokens.swift": swiftFile(
            imports: [],
            declaration: ["public extension ColorToken {"],
            members: values + [all]
        ),
        "SightColor.swift": swiftFile(
            imports: ["SwiftUI"],
            declaration: [
                "/// The color tokens as colors that follow the theme and Increase Contrast.",
                "///",
                "/// Each one loads from the package's asset catalog. Its values are in ``ColorToken``.",
                "public enum SightColor {",
            ],
            members: colorConstants
        ),
    ]
}

func typeFile(_ types: [TypeToken]) -> String {
    let styles = types.map { type in
        ["    /// `\(type.name)`, in the \(type.group) group."] + constant(
            "static let \(type.swiftName)",
            "TypeStyle",
            [
                "name: \"\(type.name)\"", "family: .\(type.family)", "size: \(type.size)",
                "lineHeight: \(type.lineHeight)", "weight: .\(type.weight)",
            ]
        )
    }
    let all = allList(
        "static let all: [TypeStyle]",
        types.map(\.swiftName),
        doc: "Every type style, in the order of tokens.json."
    )
    return swiftFile(imports: [], declaration: ["public extension TypeStyle {"], members: styles + [all])
}

func dimensionFile(_ kind: String, _ tokens: [DimensionToken]) -> (name: String, contents: String) {
    let name = "Sight\(kind.prefix(1).uppercased())\(kind.dropFirst())"
    let constants = tokens.map { token in
        let lint = token.swiftName.contains("_") ? " // swiftlint:disable:this identifier_name" : ""
        return docComment(token.usage ?? "The `\(token.name)` token.")
            + ["    public static let \(token.swiftName): CGFloat = \(token.value)\(lint)"]
    }
    let items = tokens.map { "DimensionToken(name: \"\($0.name)\", value: \($0.swiftName))" }
    let all = allList(
        "public static let all: [DimensionToken]",
        items,
        doc: "Every \(kind) token, in the order of tokens.json."
    )
    let declaration = ["/// The \(kind) tokens, in points.", "public enum \(name) {"]
    return ("\(name).swift", swiftFile(imports: ["CoreGraphics"], declaration: declaration, members: constants + [all]))
}

// MARK: - Asset catalog

let catalogInfo = """
  "info" : {
    "author" : "gen-tokens",
    "version" : 1
  }
"""

/// One entry of a color set, as Xcode writes it: keys sorted, two-space indent.
func colorSetEntry(_ color: RGBA, appearances: [(String, String)]) -> String {
    let component = { (shift: UInt32) in String(format: "0x%02X", (color.rgb >> shift) & 0xFF) }
    let thousandths = (Int(color.alpha) * 1000 + 127) / 255
    let alpha = "\(thousandths / 1000).\(String(format: "%03d", thousandths % 1000))"
    let list = appearances.map { appearance, value in
        "        {\n          \"appearance\" : \"\(appearance)\",\n          \"value\" : \"\(value)\"\n        }"
    }
    let appearanceLines = list.isEmpty ? "" : "      \"appearances\" : [\n\(list.joined(separator: ",\n"))\n      ],\n"
    return """
        {
    \(appearanceLines)      "color" : {
            "color-space" : "srgb",
            "components" : {
              "alpha" : "\(alpha)",
              "blue" : "\(component(0))",
              "green" : "\(component(8))",
              "red" : "\(component(16))"
            }
          },
          "idiom" : "universal"
        }
    """
}

func colorSet(_ color: ColorToken) -> String {
    let dark = ("luminosity", "dark"), high = ("contrast", "high")
    var entries = [
        colorSetEntry(color.standard.light, appearances: []),
        colorSetEntry(color.standard.dark, appearances: [dark]),
    ]
    if let contrast = color.increaseContrast {
        entries += [
            colorSetEntry(contrast.light, appearances: [high]),
            colorSetEntry(contrast.dark, appearances: [dark, high]),
        ]
    }
    return "{\n  \"colors\" : [\n\(entries.joined(separator: ",\n"))\n  ],\n\(catalogInfo)\n}\n"
}

func render(_ tokens: Tokens) -> [String: String] {
    var files = colorFiles(tokens.colors)
    files["TypeStyle+Tokens.swift"] = typeFile(tokens.types)
    for (kind, list) in tokens.dimensions {
        let file = dimensionFile(kind, list)
        files[file.name] = file.contents
    }
    files["Tokens.xcassets/Contents.json"] = "{\n\(catalogInfo)\n}\n"
    for color in tokens.colors {
        files["Tokens.xcassets/\(color.name).colorset/Contents.json"] = colorSet(color)
    }
    return files
}

// MARK: - Output folder

/// Brings `folder` in line with `files`, or only lists the differences when `check` is set.
func sync(_ files: [String: String], to folder: URL, check: Bool) throws -> [String] {
    let manager = FileManager.default
    let root = folder.resolvingSymlinksInPath().path + "/"
    var existing: [String] = []
    if let enumerator = manager.enumerator(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) {
        for case let url as URL in enumerator {
            existing.append(String(url.resolvingSymlinksInPath().path.dropFirst(root.count)))
        }
    }
    let folders = Set(files.keys.flatMap { path in
        path.split(separator: "/").dropLast().indices.map { path.split(separator: "/")[...$0].joined(separator: "/") }
    })
    var changes: [String] = []
    for (path, contents) in files.sorted(by: { $0.key < $1.key }) {
        let url = folder.appending(path: path), data = Data(contents.utf8)
        guard (try? Data(contentsOf: url)) != data else { continue }
        changes.append("\(existing.contains(path) ? "changed" : "missing"): \(path)")
        if !check {
            try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        }
    }
    var removed: [String] = []
    for path in existing.sorted() where files[path] == nil && !folders.contains(path) {
        guard !removed.contains(where: { path.hasPrefix("\($0)/") }) else { continue }
        changes.append("not generated: \(path)")
        removed.append(path)
        if !check {
            try manager.removeItem(at: folder.appending(path: path))
        }
    }
    return changes
}

// MARK: - Main

func fail(_ message: String, status: Int32) -> Never {
    FileHandle.standardError.write(Data("gen-tokens: \(message)\n".utf8))
    exit(status)
}

func describe(_ error: DecodingError) -> String {
    let context: DecodingError.Context
    switch error {
    case let .typeMismatch(_, found), let .valueNotFound(_, found), let .keyNotFound(_, found),
         let .dataCorrupted(found):
        context = found
    @unknown default:
        return "\(error)"
    }
    let path = context.codingPath.map { $0.intValue.map { "[\($0)]" } ?? ".\($0.stringValue)" }.joined()
    return "\(path.isEmpty ? "" : "at \(path.dropFirst()): ")\(context.debugDescription)"
}

let usage = "usage: Scripts/gen-tokens [--check] [--tokens FILE]"
var check = false
var inputPath = tokensPath
var arguments = CommandLine.arguments.dropFirst()
while let argument = arguments.popFirst() {
    switch argument {
    case "--check":
        check = true
    case "--tokens":
        guard let path = arguments.popFirst() else { fail(usage, status: 2) }
        inputPath = path
    case "-h", "--help":
        print(usage)
        exit(0)
    default:
        fail("unknown argument \(argument)\n\(usage)", status: 2)
    }
}

guard FileManager.default.fileExists(atPath: "Packages/SightUI/Package.swift") else {
    fail("run this from the repository root, or run Scripts/gen-tokens", status: 2)
}

do {
    let data = try Data(contentsOf: URL(filePath: inputPath))
    let file: TokenFile
    do {
        file = try JSONDecoder().decode(TokenFile.self, from: data)
    } catch let error as DecodingError {
        throw TokenError(message: "\(inputPath) is not in the expected shape: \(describe(error))")
    }
    let changes = try sync(render(resolve(file)), to: URL(filePath: outputPath), check: check)
    if check, !changes.isEmpty {
        let list = changes.map { "\n  \($0)" }.joined()
        fail("the generated token files do not match \(inputPath):\(list)\nRun Scripts/gen-tokens.", status: 1)
    }
    let verb = check ? "match" : changes.isEmpty ? "already matched" : "now match"
    print("The generated token files in \(outputPath) \(verb) \(inputPath).")
} catch let error as TokenError {
    fail("error: \(error.message)", status: 1)
} catch {
    fail("error: \(error.localizedDescription)", status: 1)
}
