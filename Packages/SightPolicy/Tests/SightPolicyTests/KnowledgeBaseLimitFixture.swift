// SPDX-License-Identifier: Apache-2.0

import SightCore
import SightNet
@testable import SightPolicy

/// The largest knowledge base files the reader accepts, in the shapes that cost the decision table's pool the most
/// (M3-22
/// part a). Every name is made of a label of its own and filler labels, so it is valid, never nested under another, and
/// of exactly the length asked for.
struct KnowledgeBaseLimitFile {
    /// A shape: how many services, how many own and shared domains each, and how long a key is.
    struct Shape {
        let name: String
        let services: Int
        let own: Int
        let shared: Int
        let keyBytes: Int
    }

    /// Few and long names: 71 services of 32 own and 8 shared domains, names of nearly 253 bytes.
    static let fewestLongest = Shape(name: "the fewest, longest names", services: 71, own: 32, shared: 8, keyBytes: 12)
    /// The most, shortest names: the most domains a file may list, 512 services of 32 own domains.
    static let mostShortest = Shape(name: "the most, shortest names", services: 512, own: 32, shared: 0, keyBytes: 12)
    /// The most services: 2,048 of them with keys of 64 bytes, 8 domains each.
    static let mostServices = Shape(name: "the most services", services: 2048, own: 8, shared: 0, keyBytes: 64)
    /// The full file of the plan: 2,048 services of 8 domains, with keys such as `service-1234`.
    static let regular = Shape(name: "2,048 services of 8 domains", services: 2048, own: 8, shared: 0, keyBytes: 12)

    static let worst = [fewestLongest, mostShortest, mostServices]

    /// The file's bytes, the length of the domains in it and what it costs the pool.
    let bytes: [UInt8]
    let nameBytes: Int
    let poolBytes: Int

    static func key(_ number: Int, bytes: Int) -> String {
        let start = "s\(number)-"
        return start + String(repeating: "k", count: max(0, bytes - start.utf8.count))
    }

    /// A name of exactly `length` bytes: `unique`, then filler labels of `b`, none longer than 63 bytes.
    static func name(_ unique: String, length: Int) -> String {
        let remaining = length - unique.utf8.count - 1
        let labels = (remaining + 1 + 63) / 64
        let characters = remaining - (labels - 1)
        let parts = (0 ..< labels).map {
            String(repeating: "b", count: characters / labels + ($0 < characters % labels ? 1 : 0))
        }
        return ([unique] + parts).joined(separator: ".")
    }

    static func services(_ shape: Shape, length: Int, longer: Int) -> [KnowledgeService] {
        var made = 0
        let categories = DestinationCategory.allCases
        return (0 ..< shape.services).map { place in
            func take(_ prefix: String, _ number: Int) -> String {
                defer { made += 1 }
                return name("\(prefix)\(place)x\(number)", length: length + (made < longer ? 1 : 0))
            }
            return KnowledgeService(
                key(place, bytes: shape.keyBytes),
                categories[place % categories.count],
                domains: (0 ..< shape.own).map { take("d", $0) },
                shared: (0 ..< shape.shared).map { take("s", $0) }
            )
        }
    }

    /// The cost of a shape's file to the pool, written out again from the shape and the length of its names.
    static func cost(_ shape: Shape, length: Int, longer: Int) -> Int {
        let services = (0 ..< shape.services).reduce(0) { $0 + key($1, bytes: shape.keyBytes).utf8.count + 2 }
        let categories = DestinationCategory.allCases.prefix(shape.services)
            .reduce(0) { $0 + $1.rawValue.utf8.count + 2 }
        let domains = shape.services * (shape.own + shape.shared)
        return services + categories + domains * (length + 2) + longer
    }

    /// The largest file of a shape the reader accepts: the longest names for which the file is within 1 MiB and its
    /// cost
    /// within the limit, and then as many names one byte longer as still fit. `over` lets the cost go that many bytes
    /// past
    /// the limit: with 1, a file one byte past it if the pool is what binds.
    init(_ shape: Shape, over: Int = 0) {
        let domains = shape.services * (shape.own + shape.shared)
        func fits(_ length: Int) -> Bool {
            Self.cost(shape, length: length, longer: 0) <= DestinationLimits.tablePoolBytes
                && KnowledgeBaseFixture.file(Self.services(shape, length: length, longer: 0)).count
                <= DestinationLimits.fileBytes
        }
        var low = 12
        var high = HostName.maximumBytes
        while low < high {
            let middle = (low + high + 1) / 2
            if fits(middle) {
                low = middle
            } else {
                high = middle - 1
            }
        }
        let base = KnowledgeBaseFixture.file(Self.services(shape, length: low, longer: 0)).count
        let poolRoom = DestinationLimits.tablePoolBytes - Self.cost(shape, length: low, longer: 0) + over
        let fileRoom = DestinationLimits.fileBytes - base
        let longer = low >= HostName.maximumBytes ? 0 : min(poolRoom, fileRoom, domains)
        nameBytes = low
        bytes = KnowledgeBaseFixture.file(Self.services(shape, length: low, longer: longer))
        poolBytes = Self.cost(shape, length: low, longer: longer)
    }
}
