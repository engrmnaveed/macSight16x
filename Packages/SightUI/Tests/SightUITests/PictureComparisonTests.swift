// SPDX-License-Identifier: Apache-2.0

import CoreGraphics
import Foundation
import SwiftUI
import Testing

/// The comparison every reference check rests on, held to its rule with differences planted in small pictures: a
/// picture passes only at the reference's size and with no channel of any pixel off by more than the tolerance.
///
/// `Comparison` passes over a row that is the same whole, so the plants sit where a row or a column could be missed.
struct PictureComparisonTests {
    /// A picture's bytes: 9 by 7 pixels, opaque, no two rows alike, and every channel far enough from 0 and 255 that
    /// a plant can move it either way. Wider than high, so that a row taken for a column would show.
    private struct Picture {
        static let width = 9
        static let height = 7

        var bytes: [UInt8] = {
            var bytes: [UInt8] = []
            for row in 0 ..< height {
                for column in 0 ..< width {
                    let red = 60 + row * 9 + column
                    let green = 100 + row * 5 + column * 3
                    let blue = 180 - row * 7 - column
                    bytes += [UInt8(red), UInt8(green), UInt8(blue), 255]
                }
            }
            return bytes
        }()

        /// Moves one channel of one pixel: 0 is red, 1 green, 2 blue, 3 alpha.
        func moving(_ column: Int, _ row: Int, channel: Int = 0, by amount: Int) -> Picture {
            var moved = self
            let index = (row * Self.width + column) * 4 + channel
            moved.bytes[index] = UInt8(Int(bytes[index]) + amount)
            return moved
        }

        func image(
            width: Int = width,
            height: Int = height,
            colorSpace: CFString = CGColorSpace.sRGB
        ) throws -> CGImage {
            let space = try #require(CGColorSpace(name: colorSpace))
            let provider = try #require(CGDataProvider(data: Data(bytes) as CFData))
            return try #require(CGImage(
                width: width,
                height: height,
                bitsPerComponent: 8,
                bitsPerPixel: 32,
                bytesPerRow: width * 4,
                space: space,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: false,
                intent: .defaultIntent
            ))
        }
    }

    /// A difference planted in a picture, and what the comparison must say of it.
    private struct Plant: CustomTestStringConvertible {
        let testDescription: String
        let picture: Picture
        /// The pixels past the tolerance, as column and row.
        let differing: [[Int]]
        let largest: Int
    }

    private static let plants: [Plant] = {
        let plain = Picture()
        let (lastColumn, lastRow) = (Picture.width - 1, Picture.height - 1)
        let columns = 0 ..< Picture.width
        let rows = 0 ..< Picture.height
        return [
            Plant(testDescription: "nothing", picture: plain, differing: [], largest: 0),
            Plant(
                testDescription: "one pixel at the tolerance",
                picture: plain.moving(4, 3, by: 2),
                differing: [],
                largest: 2
            ),
            Plant(
                testDescription: "one pixel one step past the tolerance",
                picture: plain.moving(4, 3, by: 3),
                differing: [[4, 3]],
                largest: 3
            ),
            Plant(
                testDescription: "one pixel one step past the tolerance, darker",
                picture: plain.moving(4, 3, channel: 1, by: -3),
                differing: [[4, 3]],
                largest: 3
            ),
            Plant(
                testDescription: "the first pixel",
                picture: plain.moving(0, 0, channel: 2, by: 3),
                differing: [[0, 0]],
                largest: 3
            ),
            Plant(
                testDescription: "the last column of the last row",
                picture: plain.moving(lastColumn, lastRow, channel: 2, by: -3),
                differing: [[lastColumn, lastRow]],
                largest: 3
            ),
            Plant(
                testDescription: "one pixel's alpha alone",
                picture: plain.moving(2, 5, channel: 3, by: -4),
                differing: [[2, 5]],
                largest: 4
            ),
            Plant(
                testDescription: "a line across, one pixel high",
                picture: columns.reduce(plain) { $0.moving($1, 2, by: 40) },
                differing: columns.map { [$0, 2] },
                largest: 40
            ),
            Plant(
                testDescription: "a line down, one pixel wide",
                picture: rows.reduce(plain) { $0.moving(lastColumn, $1, by: 40) },
                differing: rows.map { [lastColumn, $0] },
                largest: 40
            ),
            Plant(
                testDescription: "every pixel by 1, as the GPU's first drawings are at edges, and one by more",
                picture: rows.reduce(plain) { picture, row in
                    columns.reduce(picture) { $0.moving($1, row, by: 1) }
                }.moving(1, 4, by: 4),
                differing: [[1, 4]],
                largest: 5
            ),
            Plant(
                testDescription: "the largest difference in an earlier row than the last one",
                picture: plain.moving(3, 1, by: 50).moving(5, 6, by: 3),
                differing: [[3, 1], [5, 6]],
                largest: 50
            ),
        ]
    }()

    @Test(arguments: plants)
    private func `a planted difference is counted, measured and drawn, to the pixel`(_ plant: Plant) throws {
        let comparison = try Comparison(Picture().image(), plant.picture.image())
        #expect(comparison.sameSize)
        #expect(comparison.differing == plant.differing.count)
        #expect(comparison.largestDifference == plant.largest)
        #expect(comparison.matches == plant.differing.isEmpty)
        // The difference image is red where a pixel differs and clear everywhere else.
        let drawn = try #require(comparison.differenceImage.flatMap(Pixels.init))
        for row in 0 ..< Picture.height {
            for column in 0 ..< Picture.width {
                let expected = plant.differing.contains([column, row]) ? [255, 0, 0, 255] : [0, 0, 0, 0]
                #expect(drawn[column, row] == expected, "column \(column), row \(row)")
            }
        }
    }

    /// What the fill tests ask of a picture (`Pixels.count(in:of:tolerance:)`), against each of its pixels judged by
    /// itself: in the whole picture, in parts of it, and past its edges. Two of the rows are all one color, but for a
    /// pixel that is one step off and one that differs in its alpha alone.
    @Test(arguments: [0, 1, 3, 12])
    func `a color is counted to the pixel, inside the rectangle and the picture`(tolerance: Int) throws {
        var picture = Picture()
        for index in Picture.width * 4 * 4 ..< Picture.width * 6 * 4 {
            picture.bytes[index] = picture.bytes[Picture.width * 4 * 4 + index % 4]
        }
        picture = picture.moving(6, 4, by: 1).moving(3, 5, channel: 3, by: -4)
        let pixels = try #require(Pixels(picture.image()))
        let parts = [
            CGRect(x: 0, y: 0, width: 4.5, height: 3.5), CGRect(x: 1, y: 1, width: 2.5, height: 1.5),
            CGRect(x: 1.5, y: 2, width: 0.5, height: 0.5), CGRect(x: 2, y: 2, width: 0, height: 1),
            CGRect(x: -3, y: -3, width: 20, height: 20), CGRect(x: 3, y: 2, width: 9, height: 9),
        ]
        for part in parts {
            for color in [[96, 120, 152, 255], [97, 120, 152, 255], [60, 100, 180, 255], [90, 118, 158, 255]] {
                let expected = (Int(part.minY * 2) ..< Int(part.maxY * 2)).reduce(0) { sum, row in
                    sum + (Int(part.minX * 2) ..< Int(part.maxX * 2)).count { column in
                        guard let pixel = pixels[column, row] else { return false }
                        return zip(pixel.prefix(3), color).allSatisfy { abs($0 - $1) <= tolerance }
                    }
                }
                #expect(pixels.count(in: part, of: color, tolerance: tolerance) == expected, "\(color) in \(part)")
            }
        }
        // Two rows of nine, less the pixel that is one step off.
        #expect(pixels.count(in: parts[0], of: [96, 120, 152, 255], tolerance: 0) == 17)
    }

    @Test
    func `another size never passes, even with as many pixels or the same rows`() throws {
        let picture = Picture()
        let reference = try picture.image()
        let (width, height) = (Picture.width, Picture.height)
        let turned = try picture.image(width: height, height: width)
        let withoutLastRow = try picture.image(height: height - 1)
        let withoutLastColumn = try #require(
            reference.cropping(to: CGRect(x: 0, y: 0, width: width - 1, height: height))
        )
        for image in [turned, withoutLastRow, withoutLastColumn] {
            for comparison in [Comparison(reference, image), Comparison(image, reference)] {
                #expect(!comparison.sameSize)
                #expect(!comparison.matches)
            }
        }
    }

    @Test
    func `the same bytes in another color space are other colors, and do not pass`() throws {
        let picture = Picture()
        let comparison = try Comparison(picture.image(), picture.image(colorSpace: CGColorSpace.displayP3))
        #expect(comparison.sameSize)
        #expect(comparison.differing > 0)
        #expect(!comparison.matches)
    }

    @MainActor
    @Test
    func `a view drawn at another scale does not pass`() throws {
        let view = Color.red.frame(width: 6, height: 4)
        let reference = try ReferenceImages.image(of: view, drawing: .coreGraphics)
        let renderer = HostedProcess.renderer(of: view)
        renderer.scale = 1
        let comparison = try Comparison(reference, #require(renderer.cgImage))
        #expect(!comparison.sameSize)
        #expect(!comparison.matches)
    }

    @MainActor
    @Test(
        .enabled(if: !ReferenceImages.isRecording, "A recording run writes the picture it is asked to check.")
    )
    func `a reference that is missing fails its check, and draws no new one`() throws {
        let name = "no-such-view"
        let image = try Picture().image()
        #expect(throws: ReferenceImages.NoReference(file: "\(name)-light.png")) {
            try ReferenceImages.check(name, image: image, scheme: .light)
        }
        let written = ReferenceImages.folder.appending(path: "\(name)-light.png")
        #expect(!FileManager.default.fileExists(atPath: written.path))
    }

    @MainActor
    @Test
    func `a reference that cannot be read fails its check, and one that is cut short does not match`() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "sight-picture-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "reference.png")
        let reference = ReferenceImages.folder.appending(path: "glance-first-run-dark.png")
        let whole = try Data(contentsOf: reference)

        for bytes in [Data(), Data("not a picture".utf8), whole.prefix(40)] {
            try bytes.write(to: file)
            #expect(throws: ReferenceImages.NoReference(file: "reference.png"), "\(bytes.count) bytes") {
                try ReferenceImages.readPNG(file)
            }
        }
        // The system reads what is there of a file cut short and leaves the rest clear.
        try whole.dropLast(100).write(to: file)
        let comparison = try Comparison(ReferenceImages.readPNG(file), ReferenceImages.readPNG(reference))
        #expect(comparison.sameSize)
        #expect(!comparison.matches)
    }
}
