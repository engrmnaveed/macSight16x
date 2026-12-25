// SPDX-License-Identifier: Apache-2.0

// Measures how far apart the pictures of the app's icon are in the same file of two builds, as AppKit gives them.
//
//     swift Scripts/measure-icons.swift ONE OTHER
//
// Both are compiled catalogs (Assets.car), or both are icons in the older format (AppIcon.icns). For each size it says
// in how many pixels the two pictures differ, and by how many of 256 steps at most, in a color or in how clear the
// pixel is.
//
// It is for the written reason that these two files need before a version is published, when they differ between two
// machines (docs/engineering/releasing.md §2). Scripts/compare-builds does not ask it: what it says never makes a file
// equal, or excuses one.
//
// What it does not say:
//
// - Whether anything else in the files differs. It sees the pictures that AppKit gives of a file, one for each size it
//   knows of an icon. Of the seven in the app's catalog those are five: not the one of 128 pixels, and one of the two
//   of 1,024.
// - Whether a picture was changed on purpose. A step of a color is one, whoever made it.
// - What color a clear pixel has in the file. It is compared as it is drawn: the clearer the pixel, the less is left of
//   a step, and of a wholly clear one nothing.
//
// AppKit finds a catalog's pictures by name in a bundle. So a copy of the catalog goes into a made-up bundle, which is
// deleted again. It lies in the folder that TMPDIR names, or in the account's temporary folder. No app is opened, and
// nothing in the two files is changed.
//
// Exit status: 0 when it measured, whatever it found, and 2 when it could not.

import AppKit

struct Failure: Error {
    let message: String
}

/// A picture as it is drawn: how wide it is, in pixels and in points, and four bytes for each pixel.
struct Drawing {
    let pixels: Int
    let points: Int
    let bytes: [UInt8]

    init(_ representation: NSImageRep) throws {
        pixels = representation.pixelsWide
        points = Int(representation.size.width)
        var place = NSRect(origin: .zero, size: representation.size)
        guard (1 ... 4096).contains(pixels), let space = CGColorSpace(name: CGColorSpace.sRGB),
              let picture = representation.cgImage(forProposedRect: &place, context: nil, hints: nil),
              picture.width == pixels, picture.height == pixels, picture.bitsPerComponent == 8,
              let context = CGContext(
                  data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: pixels * 4, space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else {
            throw Failure(message: "a picture is not a square one with 8 bits for each color, or could not be drawn")
        }
        context.draw(picture, in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        guard let drawn = context.data else {
            throw Failure(message: "a picture could not be drawn")
        }
        bytes = Array(UnsafeRawBufferPointer(start: drawn, count: pixels * pixels * 4))
    }

    /// In how many pixels two pictures of one size differ, and by how many steps at most.
    func difference(from other: Drawing) -> (pixels: Int, steps: Int) {
        var different = 0, most = 0
        for pixel in stride(from: 0, to: bytes.count, by: 4) {
            let steps = (pixel ..< pixel + 4).map { abs(Int(bytes[$0]) - Int(other.bytes[$0])) }.max() ?? 0
            different += steps > 0 ? 1 : 0
            most = max(most, steps)
        }
        return (different, most)
    }
}

/// The pictures that AppKit gives of a file, the smallest first.
func drawings(in file: URL) throws -> [Drawing] {
    guard let data = try? Data(contentsOf: file) else {
        throw Failure(message: "a file could not be read")
    }
    guard file.pathExtension == "car" else {
        return try drawings(of: NSImage(data: data))
    }
    // Asked for the temporary folder, Foundation did not go by TMPDIR (macOS 27.2.1).
    let named = ProcessInfo.processInfo.environment["TMPDIR"] ?? ""
    let temporary = named.isEmpty ? FileManager.default.temporaryDirectory : URL(fileURLWithPath: named)
    let bundle = temporary.appending(path: "\(UUID().uuidString).bundle")
    defer { try? FileManager.default.removeItem(at: bundle) }
    let contents = bundle.appending(path: "Contents"), resources = contents.appending(path: "Resources")
    try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
    try data.write(to: resources.appending(path: "Assets.car"))
    // AppKit looks into the catalog of a bundle only when the bundle has an identifier. Each has its own here, so that
    // the pictures of the first are not given again for the second.
    let settings = ["CFBundleIdentifier": "measured.\(UUID().uuidString)", "CFBundlePackageType": "BNDL"]
    try PropertyListSerialization.data(fromPropertyList: settings, format: .xml, options: 0)
        .write(to: contents.appending(path: "Info.plist"))
    return try drawings(of: Bundle(url: bundle)?.image(forResource: "AppIcon"))
}

func drawings(of image: NSImage?) throws -> [Drawing] {
    guard let image, !image.representations.isEmpty else {
        throw Failure(message: "AppKit finds no picture of an icon in a file")
    }
    return try image.representations.map(Drawing.init).sorted { ($0.pixels, $0.points) < ($1.pixels, $1.points) }
}

func measure(_ paths: [String]) throws {
    let files = paths.map { URL(fileURLWithPath: $0) }
    let kinds = files.map(\.pathExtension)
    guard kinds == ["car", "car"] || kinds == ["icns", "icns"] else {
        throw Failure(message: "usage: swift Scripts/measure-icons.swift ONE OTHER, both .car or both .icns")
    }
    let one = try drawings(in: files[0]), other = try drawings(in: files[1])
    guard one.map({ [$0.pixels, $0.points] }) == other.map({ [$0.pixels, $0.points] }) else {
        throw Failure(message: "the two files do not have pictures of the same sizes")
    }
    print("In how many pixels the icon's pictures differ, as AppKit gives them of the two files:")
    for (first, second) in zip(one, other) {
        let found = first.difference(from: second)
        let said = found.pixels == 0 ? "none" : "\(found.pixels), by at most \(found.steps) of 256 steps"
        print("  \(first.pixels) x \(first.pixels), of \(first.pixels * first.pixels) pixels: \(said)")
    }
    print("Of the rest of the files this says nothing: docs/engineering/releasing.md, part 2.")
}

do {
    try measure(Array(CommandLine.arguments.dropFirst()))
} catch {
    let message = (error as? Failure)?.message ?? "a file could not be written to the temporary folder"
    FileHandle.standardError.write(Data("Scripts/measure-icons.swift: \(message)\n".utf8))
    exit(2)
}
