// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation
import ImageIO
@testable import SightUI
import SwiftUI
import Testing
import UniformTypeIdentifiers

/// Compares a view, rendered at 2×, with a reference image that a person checked against the view's frame.
///
/// References live in `References/` beside this file, one PNG per view and theme, and `References/recorded.json`
/// says which macOS release drew them. To record them again, after a change a reviewer will look at:
///
///     SIGHT_RECORD_REFERENCES=1 swift test --package-path Packages/SightUI
///
/// A recording run writes the images and fails on purpose, so it never passes unseen. A pixel differs when any
/// channel differs by more than `channelTolerance`; a comparison fails when more than `pixelTolerance` of the
/// pixels differ. Text is drawn by the system, so on a macOS release other than the one in `recorded.json` a
/// difference is recorded as a known issue rather than a failure; the geometry checks still hold there. A failed
/// comparison writes the image it drew and a difference image to `.build/frame-checks/` in this package.
@MainActor
enum ReferenceImages {
    /// The largest difference in one channel, of 255, that still counts as the same pixel.
    nonisolated static let channelTolerance = 8

    /// The share of pixels that may differ.
    nonisolated static let pixelTolerance = 0.005

    /// The scale references are drawn at: a Retina display.
    static let scale: CGFloat = 2

    static let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "References")

    static let failureFolder = URL(filePath: #filePath)
        .deletingLastPathComponent() // SightUITests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // SightUI
        .appending(path: ".build/frame-checks")

    static var isRecording: Bool {
        ProcessInfo.processInfo.environment["SIGHT_RECORD_REFERENCES"] == "1"
    }

    /// The macOS release this process runs on, as "27.2".
    static var release: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "\(version.majorVersion).\(version.minorVersion)"
    }

    /// Checks a view in a theme against its reference, or records the reference.
    static func check(_ name: String, scheme: ColorScheme, sourceLocation: SourceLocation = #_sourceLocation) throws {
        let file = "\(name)-\(scheme == .dark ? "dark" : "light")"
        let image = try render(name: name, scheme: scheme)
        let referenceURL = folder.appending(path: "\(file).png")
        if isRecording {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try writePNG(image, to: referenceURL)
            try Recorded(macOS: release).write(to: folder.appending(path: "recorded.json"))
            Issue.record(
                "Recorded \(file).png on macOS \(release). Run again without recording.",
                sourceLocation: sourceLocation
            )
            return
        }
        let recorded = try Recorded.read(from: folder.appending(path: "recorded.json"))
        let reference = try readPNG(referenceURL)
        let comparison = Comparison(reference, image)
        let compare = {
            if !comparison.matches {
                try? writeFailure(file: file, image: image, comparison: comparison)
                Issue.record(
                    "\(file): \(comparison.summary). The image drawn and the difference are in .build/frame-checks.",
                    sourceLocation: sourceLocation
                )
            }
        }
        if recorded.macOS == release {
            compare()
        } else {
            withKnownIssue(
                "References were drawn on macOS \(recorded.macOS); this is \(release). Text may render differently.",
                isIntermittent: true
            ) { compare() }
        }
    }

    /// The previews the references are of.
    static func render(name: String, scheme: ColorScheme) throws -> CGImage {
        let content = switch name {
        case "glance-first-run": AnyView(GlancePreviewContent.firstRun())
        case "glance-calm": AnyView(GlancePreviewContent.calm())
        case "glance-states": AnyView(GlancePreviewContent.states())
        default: AnyView(EmptyView())
        }
        let renderer = ImageRenderer(content: GlancePreviewFrame(scheme: scheme) { content })
        renderer.scale = scale
        return try #require(renderer.cgImage)
    }

    // MARK: Files

    struct Recorded: Codable {
        let macOS: String

        static func read(from url: URL) throws -> Recorded {
            try JSONDecoder().decode(Recorded.self, from: Data(contentsOf: url))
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

    static func readPNG(_ url: URL) throws -> CGImage {
        let source = try #require(
            CGImageSourceCreateWithURL(url as CFURL, nil),
            "No reference at \(url.lastPathComponent)"
        )
        return try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    private static func writeFailure(file: String, image: CGImage, comparison: Comparison) throws {
        try FileManager.default.createDirectory(at: failureFolder, withIntermediateDirectories: true)
        try writePNG(image, to: failureFolder.appending(path: "\(file)-drawn.png"))
        if let difference = comparison.differenceImage {
            try writePNG(difference, to: failureFolder.appending(path: "\(file)-difference.png"))
        }
    }
}

/// Two images compared pixel by pixel in 8-bit sRGB.
struct Comparison {
    let width: Int
    let height: Int
    let sameSize: Bool
    let differing: Int
    let differenceImage: CGImage?

    init(_ reference: CGImage, _ image: CGImage) {
        width = image.width
        height = image.height
        sameSize = reference.width == image.width && reference.height == image.height
        guard sameSize, let expected = Self.pixels(reference), let actual = Self.pixels(image) else {
            differing = width * height
            differenceImage = nil
            return
        }
        var mask = [UInt8](repeating: 0, count: expected.count)
        var count = 0
        for pixel in stride(from: 0, to: expected.count, by: 4) {
            let differs = (0 ..< 4).contains { channel in
                abs(Int(expected[pixel + channel]) - Int(actual[pixel + channel])) > ReferenceImages.channelTolerance
            }
            if differs {
                count += 1
                mask[pixel] = 255 // red where they differ
                mask[pixel + 3] = 255
            }
        }
        differing = count
        differenceImage = Self.image(from: mask, width: width, height: height)
    }

    var matches: Bool {
        sameSize && Double(differing) <= Double(width * height) * ReferenceImages.pixelTolerance
    }

    var summary: String {
        guard sameSize else { return "the image drawn is \(width) × \(height), not the reference's size" }
        let share = Double(differing) / Double(max(width * height, 1)) * 100
        return "\(differing) of \(width * height) pixels differ (\(String(format: "%.2f", share))%)"
    }

    private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)

    /// The image's pixels as RGBA, 8 bits a channel, premultiplied, in sRGB.
    private static func pixels(_ image: CGImage) -> [UInt8]? {
        guard let colorSpace else { return nil }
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
        return drawn ? buffer : nil
    }

    private static func image(from pixels: [UInt8], width: Int, height: Int) -> CGImage? {
        guard let colorSpace, let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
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
