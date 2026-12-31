// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation
import ImageIO
@testable import SightUI
import SwiftUI
import Testing
import UniformTypeIdentifiers

/// Guards a view against change: it is rendered at 2× and compared with a reference image.
///
/// A person compared each reference with its frame when it was recorded; this test only says whether the view still
/// draws what was recorded. A green test does not mean "matches the design". References live in `References/` beside
/// this file, one PNG per view and theme, and `References/recorded.json` says which macOS release drew them. To
/// record them again, after a change a reviewer will look at:
///
///     SIGHT_RECORD_REFERENCES=1 swift test --package-path Packages/SightUI
///
/// A recording run writes the images and fails on purpose, so it never passes unseen. Comparison is strict: a pixel
/// may differ by at most `channelTolerance` of 255 in any channel, and no pixel may differ by more. The system draws
/// text, so on a macOS release other than the one in `recorded.json` the comparison is skipped, with the reason.
/// A failed comparison writes the image it drew and a difference image to `.build/frame-checks/` in this package, where
/// it was tested: `Scripts/check` tests a copy of it in another folder, which its output names.
@MainActor
enum ReferenceImages {
    /// The largest difference in one channel, of 255, a pixel may have.
    nonisolated static let channelTolerance = 2

    /// The scale references are drawn at: a Retina display.
    static let scale: CGFloat = 2

    nonisolated static let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "References")

    static let failureFolder = URL(filePath: #filePath)
        .deletingLastPathComponent() // SightUITests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // SightUI
        .appending(path: ".build/frame-checks")

    nonisolated static var isRecording: Bool {
        ProcessInfo.processInfo.environment["SIGHT_RECORD_REFERENCES"] == "1"
    }

    /// The macOS release this process runs on, as "27.2".
    nonisolated static var release: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "\(version.majorVersion).\(version.minorVersion)"
    }

    /// The release the references were drawn on, or `nil` if `recorded.json` does not say. Then every comparison is
    /// skipped, and `RecordedReleaseTests` fails, so that such a run is never green.
    nonisolated static var recordedRelease: String? {
        try? Recorded.release(in: folder)
    }

    /// Whether the comparison runs here: when recording, or on the release that drew the references.
    nonisolated static var runs: Bool {
        isRecording || recordedRelease == release
    }

    /// Why the comparison is skipped here, for the test report and `Scripts/check`.
    nonisolated static var skipReason: String {
        "Frame check skipped: references are from macOS \(recordedRelease ?? "unknown"), this is macOS \(release). "
            + "The geometry and fill checks still ran."
    }

    /// Checks a view in a theme against its reference, or records the reference.
    static func check(_ name: String, scheme: ColorScheme, sourceLocation: SourceLocation = #_sourceLocation) throws {
        try check(name, image: render(name: name, scheme: scheme), scheme: scheme, sourceLocation: sourceLocation)
    }

    /// Checks an image already drawn against the reference of a name and theme, or records the reference.
    static func check(
        _ name: String,
        image: CGImage,
        scheme: ColorScheme,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let file = "\(name)-\(scheme == .dark ? "dark" : "light")"
        let referenceURL = folder.appending(path: "\(file).png")
        if isRecording {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try writePNG(image, to: referenceURL)
            try Recorded(macOS: release).write(to: folder.appending(path: "recorded.json"))
            let message = "Recorded \(file).png on macOS \(release). "
                + "Compare it with its frame, then run again without recording."
            Issue.record(Comment(rawValue: message), sourceLocation: sourceLocation)
            return
        }
        let comparison = try Comparison(readPNG(referenceURL), image)
        if !comparison.matches {
            try? writeFailure(file: file, image: image, comparison: comparison)
            Issue.record(
                """
                \(file): \(comparison.summary). The image drawn and the difference are in .build/frame-checks of \
                SightUI, in the folder where it was tested.
                """,
                sourceLocation: sourceLocation
            )
        }
    }

    /// What draws a view into an image.
    enum Drawing {
        /// `ImageRenderer.cgImage`, which draws on the GPU. The references are drawn this way.
        ///
        /// The GPU's first drawings of each kind of shape in a process differ from its later ones by 1 of 255 at
        /// anti-aliased edges (views.md §5.2), and when the change comes depends on how busy the machine is.
        /// `channelTolerance` covers it.
        case gpu

        /// `ImageRenderer.render` into a bitmap of the test's own, which Core Graphics draws without the GPU. It
        /// draws the same from the first time, so it shows whether a view draws the same each time. Its text edges
        /// differ from the GPU's, so it is never compared with a reference.
        case coreGraphics
    }

    /// The previews the references are of.
    static func render(name: String, scheme: ColorScheme, drawing: Drawing = .gpu) throws -> CGImage {
        let content = switch name {
        case "glance-first-run": AnyView(GlancePreviewContent.firstRun())
        case "glance-calm": AnyView(GlancePreviewContent.calm())
        case "glance-states": AnyView(GlancePreviewContent.states())
        case "glance-desktop": AnyView(GlancePreviewContent.desktop())
        case "dropdown-cpu": AnyView(DropdownPreviewContent.cpu())
        case "dropdown-cpu-pointed": AnyView(DropdownPreviewContent.cpuPointed())
        case "dropdown-cpu-states": AnyView(DropdownPreviewContent.cpuStates())
        case "dropdown-memory": AnyView(DropdownPreviewContent.memory())
        case "dropdown-memory-states": AnyView(DropdownPreviewContent.memoryStates())
        default: AnyView(EmptyView())
        }
        // A dropdown is drawn whole, as its preview is: a region that scrolls does not render into an image.
        return try render(content.environment(\.dropdownHeightLimit, .infinity), scheme: scheme, drawing: drawing)
    }

    /// Any view in the preview frame, at the references' scale.
    static func render(_ view: some View, scheme: ColorScheme, drawing: Drawing = .gpu) throws -> CGImage {
        try image(of: GlancePreviewFrame(scheme: scheme) { view }, drawing: drawing)
    }

    /// A view as it is, at the references' scale.
    static func image(of view: some View, drawing: Drawing) throws -> CGImage {
        let renderer = HostedProcess.renderer(of: view)
        renderer.scale = scale
        switch drawing {
        case .gpu:
            return try #require(renderer.cgImage)
        case .coreGraphics:
            var drawn: CGImage?
            renderer.render(rasterizationScale: scale) { size, draw in
                guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
                      let context = CGContext(
                          data: nil,
                          width: Int((size.width * scale).rounded(.up)),
                          height: Int((size.height * scale).rounded(.up)),
                          bitsPerComponent: 8,
                          bytesPerRow: 0,
                          space: colorSpace,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                      )
                else { return }
                context.scaleBy(x: scale, y: scale)
                draw(context)
                drawn = context.makeImage()
            }
            return try #require(drawn)
        }
    }

    // MARK: Files

    /// `recorded.json` is not there, cannot be read, or does not name a macOS release the way `release` does.
    struct NoRecordedRelease: Error, Equatable, CustomStringConvertible {
        var description: String {
            "References/recorded.json does not say which macOS release drew the references, in the form \"27.2\". "
                + "Without it, no reference is compared with what a view draws."
        }
    }

    struct Recorded: Codable {
        let macOS: String

        /// The release that drew the references in a folder, as its `recorded.json` says.
        static func release(in folder: URL) throws -> String {
            let url = folder.appending(path: "recorded.json")
            guard let data = try? Data(contentsOf: url), // may be missing: the error thrown below says so
                  let recorded = try? JSONDecoder().decode(Recorded.self, from: data),
                  recorded.macOS.wholeMatch(of: /[0-9]+\.[0-9]+/) != nil
            else { throw NoRecordedRelease() }
            return recorded.macOS
        }

        func write(to url: URL) throws {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try (encoder.encode(self) + Data("\n".utf8)).write(to: url)
        }
    }

    static func writePNG(_ image: CGImage, to url: URL) throws {
        let destination = try #require(
            CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        )
        CGImageDestinationAddImage(destination, image, nil)
        try #require(CGImageDestinationFinalize(destination))
    }

    /// A reference that is not there, or that holds no picture. A check that meets one fails with it.
    struct NoReference: Error, Equatable, CustomStringConvertible {
        let file: String

        var description: String {
            "No reference picture can be read at \(file)."
        }
    }

    static func readPNG(_ url: URL) throws -> CGImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { throw NoReference(file: url.lastPathComponent) }
        return image
    }

    private static func writeFailure(file: String, image: CGImage, comparison: Comparison) throws {
        try FileManager.default.createDirectory(at: failureFolder, withIntermediateDirectories: true)
        try writePNG(image, to: failureFolder.appending(path: "\(file)-drawn.png"))
        if let difference = comparison.differenceImage {
            try writePNG(difference, to: failureFolder.appending(path: "\(file)-difference.png"))
        }
    }
}

/// An image's pixels in 8-bit sRGB, premultiplied RGBA, row by row from the top.
struct Pixels {
    let width: Int
    let height: Int
    let bytes: [UInt8]

    private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)

    init?(_ image: CGImage) {
        guard let colorSpace = Self.colorSpace else { return nil }
        var buffer = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let drawn = buffer.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(
                data: bytes.baseAddress,
                width: image.width,
                height: image.height,
                bitsPerComponent: 8,
                bytesPerRow: image.width * 4,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        guard drawn else { return nil }
        width = image.width
        height = image.height
        bytes = buffer
    }

    /// The red, green, blue and alpha of the pixel at a column and row, or `nil` outside the image.
    subscript(column: Int, row: Int) -> [Int]? {
        guard (0 ..< width).contains(column), (0 ..< height).contains(row) else { return nil }
        let start = (row * width + column) * 4
        return bytes[start ..< start + 4].map(Int.init)
    }

    /// The bytes of a row's pixels at some columns, all of them inside the image, four to a pixel.
    func run(_ row: Int, _ columns: Range<Int>) -> ArraySlice<UInt8> {
        bytes[(row * width + columns.lowerBound) * 4 ..< (row * width + columns.upperBound) * 4]
    }

    /// Whether a row holds the same bytes, every channel of every pixel, as the same row of an image of the same size.
    func hasSameBytes(as other: Pixels, inRow row: Int) -> Bool {
        let row = row * width * 4 ..< (row + 1) * width * 4
        return bytes.withUnsafeBytes { bytes in
            other.bytes.withUnsafeBytes { others in
                memcmp(
                    UnsafeRawBufferPointer(rebasing: bytes[row]).baseAddress,
                    UnsafeRawBufferPointer(rebasing: others[row]).baseAddress,
                    row.count
                ) == 0
            }
        }
    }

    /// The columns of a row whose pixels are not the same bytes, in any channel, in an image of the same size.
    func columns(inRow row: Int, notAsIn other: Pixels) -> [Int] {
        bytes.withUnsafeBytes { bytes in
            other.bytes.withUnsafeBytes { others in
                let (pixels, otherPixels) = (bytes.bindMemory(to: UInt32.self), others.bindMemory(to: UInt32.self))
                var columns: [Int] = []
                var column = 0
                while column < width {
                    if pixels[row * width + column] != otherPixels[row * width + column] {
                        columns.append(column)
                    }
                    column += 1
                }
                return columns
            }
        }
    }

    /// Whether every pixel has one color, as when nothing was drawn.
    var isUniform: Bool {
        stride(from: 4, to: bytes.count, by: 4).allSatisfy { bytes[$0 ..< $0 + 4].elementsEqual(bytes[0 ..< 4]) }
    }

    /// A difference image: red where a pixel differs past `tolerance`, clear elsewhere.
    static func image(from mask: [UInt8], width: Int, height: Int) -> CGImage? {
        guard let colorSpace, let provider = CGDataProvider(data: Data(mask) as CFData) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }
}

/// Two images compared pixel by pixel: every channel of every pixel within `ReferenceImages.channelTolerance`.
///
/// A row whose bytes are all the same in both images is passed over whole: it holds no pixel that differs, so it adds
/// nothing to the count, the largest difference or the difference image. In the rows that are left, so is every pixel
/// whose bytes are the same. Only the others are read channel by channel. In a debug build, which is how tests run,
/// reading every pixel of the references took minutes of processor time a run, and nearly every row is the same. How
/// many are not depends on how busy the machine is: the GPU's first drawings differ from its later ones by 1 of 255 at
/// the edges of text (`ReferenceImages.Drawing.gpu`), and so in most rows of a page.
struct Comparison {
    let width: Int
    let height: Int
    let sameSize: Bool
    let differing: Int
    let largestDifference: Int
    let differenceImage: CGImage?

    init(_ reference: CGImage, _ image: CGImage) {
        width = image.width
        height = image.height
        sameSize = reference.width == image.width && reference.height == image.height
        guard sameSize, let expected = Pixels(reference), let actual = Pixels(image) else {
            differing = width * height
            largestDifference = 255
            differenceImage = nil
            return
        }
        var mask = [UInt8](repeating: 0, count: expected.bytes.count)
        var count = 0
        var largest = 0
        for row in 0 ..< height where !expected.hasSameBytes(as: actual, inRow: row) {
            for column in expected.columns(inRow: row, notAsIn: actual) {
                let pixel = (row * width + column) * 4
                var difference = 0
                for channel in pixel ..< pixel + 4 {
                    difference = max(difference, abs(Int(expected.bytes[channel]) - Int(actual.bytes[channel])))
                }
                largest = max(largest, difference)
                if difference > ReferenceImages.channelTolerance {
                    count += 1
                    mask[pixel] = 255
                    mask[pixel + 3] = 255
                }
            }
        }
        differing = count
        largestDifference = largest
        differenceImage = Pixels.image(from: mask, width: width, height: height)
    }

    var matches: Bool {
        sameSize && differing == 0
    }

    var summary: String {
        guard sameSize else { return "the image drawn is \(width) × \(height), not the reference's size" }
        return "\(differing) of \(width * height) pixels differ by more than \(ReferenceImages.channelTolerance) "
            + "of 255 (largest difference \(largestDifference))"
    }
}
