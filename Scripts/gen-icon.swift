// SPDX-License-Identifier: Apache-2.0

// Draws the app's icon from the design system's tokens. This script is the icon's design file.
//
//     Scripts/gen-icon                 write the icon's files
//     Scripts/gen-icon --check         exit 1 if the icon's files are not what this draws; write nothing
//     Scripts/gen-icon --tokens FILE   read FILE (a path from the repository root) instead of tokens.json
//
// Reads docs/design/design-system/tokens.json and writes App/AppIcon.icon/, an Icon Composer file: icon.json and two
// layers, Assets/lit.svg and Assets/unlit.svg. Any other file there that is not hidden is removed.
//
// - The icon is the 16-cell mark in its fixed pattern (docs/design/design-system/README.md §3), centered on a ground
//   that runs to the edge. macOS cuts the rounded shape, so none is drawn here.
// - Three looks: default (ink on paper), dark (the same tokens' dark values) and mono, from which macOS makes the clear
//   and tinted looks. Mono is white: left to macOS, an ink mark all but disappears there.
// - The layers are flat. Glass, highlights, shadow and translucency are off.
// - The same tokens.json always gives byte-identical files.
//
// Run from the repository root; Scripts/gen-icon does that. Uses Foundation only.

import Foundation

let tokensPath = "docs/design/design-system/tokens.json"
let outputPath = "App/AppIcon.icon"

struct IconError: Error {
    let message: String
}

// MARK: - tokens.json

struct TokenFile: Decodable {
    struct Group: Decodable { let tokens: [ColorEntry] }

    let color: Group
}

/// A color token. One that is an alias of another has no value per theme, and the icon uses none of those.
struct ColorEntry: Decodable {
    enum CodingKeys: CodingKey { case name, value }

    let name: String
    let perTheme: [String: String]?

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        perTheme = try? container.decode([String: String].self, forKey: .value)
    }
}

/// An sRGB color, 0xRRGGBB, and its opacity from 0 to 255.
struct RGBA {
    let rgb: UInt32
    let alpha: UInt32

    /// The color as an Icon Composer file writes it. It is always opaque: opacity belongs to the layer there.
    var iconComposer: String {
        let part = { (shift: UInt32) in String(format: "%.5f", Double((rgb >> shift) & 0xFF) / 255) }
        return "srgb:\(part(16)),\(part(8)),\(part(0)),1.00000"
    }
}

/// A color token in both themes.
struct Paint {
    let light: RGBA
    let dark: RGBA

    init(_ name: String, in file: TokenFile) throws {
        let values = file.color.tokens.first { $0.name == name }?.perTheme
        func value(_ theme: String) throws -> RGBA {
            guard let hex = values?[theme], hex.hasPrefix("#"), hex.count == 7 || hex.count == 9,
                  hex.dropFirst().allSatisfy(\.isHexDigit), let number = UInt32(hex.dropFirst(), radix: 16)
            else {
                throw IconError(message: "the color \(name) has no hex value of its own for \(theme)")
            }
            return hex.count == 9 ? RGBA(rgb: number >> 8, alpha: number & 0xFF) : RGBA(rgb: number, alpha: 0xFF)
        }
        light = try value("light")
        dark = try value("dark")
    }
}

// MARK: - The mark

/// The brand pattern: how many cells are lit from the left in each row, top to bottom.
let litCells = [3, 2, 4, 1]

/// A cell and the gap to the next, in the mark's own unit, as in the menu bar glyph. The mark is 15 units wide.
let cell = 3.0, gap = 1.0

/// The square an Icon Composer file is drawn in.
let canvas = 1024.0

/// The canvas as macOS shows it in a finished icon of 1024: 824, with a margin around it. Measured on what Xcode 27.3
/// makes of this file. No page of Apple's that we found gives it.
let shown = 824.0

/// The mark's side in a finished icon of 1024. 480 is 15 times 32, so a cell and a gap are whole pixels in every size
/// from 64 up.
let markSide = 480.0

/// One layer: the cells that are lit, or those that are not. Its colors are in icon.json.
func svg(lit: Bool) -> String {
    let side = markSide * canvas / shown
    let unit = side / (4 * cell + 3 * gap)
    let inset = (canvas - side) / 2
    var lines = [#"<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">"#]
    for (row, count) in litCells.enumerated() {
        for column in 0 ..< 4 where (column < count) == lit {
            // The artboards round a cell's corners by a sixth of its side (2 px of 12, `radius-xs`).
            lines.append(String(
                format: ##"  <rect x="%.3f" y="%.3f" width="%.3f" height="%.3f" rx="%.3f" fill="#000000"/>"##,
                inset + Double(column) * (cell + gap) * unit, inset + Double(row) * (cell + gap) * unit,
                cell * unit, cell * unit, cell * unit / 6
            ))
        }
    }
    return (lines + ["</svg>", ""]).joined(separator: "\n")
}

// MARK: - icon.json

func iconJSON(ground: Paint, lit: Paint, unlit: Paint, mono: RGBA) throws -> Data {
    guard unlit.light.alpha == unlit.dark.alpha else {
        throw IconError(message: "cell-off has two opacities, and a layer has one for every look")
    }
    // A fill is written as opaque, so an opacity given to any other color here would be lost without a word.
    guard [ground.light, ground.dark, lit.light, lit.dark, mono].allSatisfy({ $0.alpha == 0xFF }) else {
        throw IconError(message: "surface-0, cell-on or surface-1 is not opaque, and the icon would not show that")
    }
    func fill(_ color: RGBA, appearance: String? = nil) -> [String: Any] {
        var entry: [String: Any] = ["value": ["solid": color.iconComposer]]
        entry["appearance"] = appearance
        return entry
    }
    func layer(_ name: String, _ paint: Paint) -> [String: Any] {
        [
            "fill-specializations": [
                fill(paint.light), fill(paint.dark, appearance: "dark"), fill(mono, appearance: "tinted"),
            ],
            "glass": false,
            "image-name": "\(name).svg",
            "name": name,
            "opacity": Double(paint.light.alpha) / 255,
        ]
    }
    let group: [String: Any] = [
        "layers": [layer("lit", lit), layer("unlit", unlit)],
        "shadow": ["kind": "none", "opacity": 0.5],
        "specular": false,
        "translucency": ["enabled": false, "value": 0.5],
    ]
    let icon: [String: Any] = [
        "fill-specializations": [fill(ground.light), fill(ground.dark, appearance: "dark")],
        "groups": [group],
        "supported-platforms": ["squares": ["macOS"]],
    ]
    return try JSONSerialization.data(
        withJSONObject: icon,
        options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    )
}

func render(_ file: TokenFile) throws -> [String: Data] {
    try [
        "Assets/lit.svg": Data(svg(lit: true).utf8),
        "Assets/unlit.svg": Data(svg(lit: false).utf8),
        "icon.json": iconJSON(
            ground: Paint("surface-0", in: file),
            lit: Paint("cell-on", in: file),
            unlit: Paint("cell-off", in: file),
            // White, as the cards are in light.
            mono: Paint("surface-1", in: file).light
        ),
    ]
}

// MARK: - Output folder

/// Stops when the icon's folder, or anything in it, is a symbolic link: a layer could be written through it, and so
/// outside that folder. What is found is left as it is.
func refuseLinks(in folder: URL) throws {
    let manager = FileManager.default
    var paths = [outputPath]
    if let enumerator = manager.enumerator(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) {
        for case let url as URL in enumerator {
            paths.append(url.path)
        }
    }
    // Reading a link's target fails for everything that is not a link, and follows none.
    if let link = paths.first(where: { (try? manager.destinationOfSymbolicLink(atPath: $0)) != nil }) {
        let name = link == outputPath ? link : "\(URL(filePath: link).lastPathComponent) in \(outputPath)"
        throw IconError(message: "\(name) is a link, and the icon is plain files. Remove it, then run Scripts/gen-icon")
    }
}

/// Brings `folder` in line with `files`, or only lists the differences when `check` is set.
func sync(_ files: [String: Data], to folder: URL, check: Bool) throws -> [String] {
    try refuseLinks(in: folder)
    let manager = FileManager.default
    let root = folder.resolvingSymlinksInPath().path + "/"
    var existing: Set<String> = []
    if let enumerator = manager.enumerator(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) {
        for case let url as URL in enumerator where !url.hasDirectoryPath {
            existing.insert(String(url.resolvingSymlinksInPath().path.dropFirst(root.count)))
        }
    }
    var changes: [String] = []
    for (path, contents) in files.sorted(by: { $0.key < $1.key }) {
        let url = folder.appending(path: path)
        guard (try? Data(contentsOf: url)) != contents else { continue }
        changes.append("\(existing.contains(path) ? "changed" : "missing"): \(path)")
        if !check {
            try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try contents.write(to: url, options: .atomic)
        }
    }
    for path in existing.subtracting(files.keys).sorted() {
        changes.append("not drawn: \(path)")
        if !check {
            try manager.removeItem(at: folder.appending(path: path))
        }
    }
    return changes
}

// MARK: - Main

func fail(_ message: String, status: Int32) -> Never {
    FileHandle.standardError.write(Data("gen-icon: \(message)\n".utf8))
    exit(status)
}

let usage = "usage: Scripts/gen-icon [--check] [--tokens FILE]"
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

guard FileManager.default.fileExists(atPath: "App/Info.plist") else {
    fail("run this from the repository root, or run Scripts/gen-icon", status: 2)
}

do {
    let data = try Data(contentsOf: URL(filePath: inputPath))
    let changes = try sync(
        render(JSONDecoder().decode(TokenFile.self, from: data)), to: URL(filePath: outputPath), check: check
    )
    if check, !changes.isEmpty {
        let list = changes.map { "\n  \($0)" }.joined()
        fail("the icon's files are not what \(inputPath) gives:\(list)\nRun Scripts/gen-icon.", status: 1)
    }
    let verb = check ? "match" : changes.isEmpty ? "already matched" : "now match"
    print("The icon's files in \(outputPath) \(verb) \(inputPath).")
} catch let error as IconError {
    fail("error: \(error.message)", status: 1)
} catch {
    fail("error: \(error.localizedDescription)", status: 1)
}
