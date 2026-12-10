// SPDX-License-Identifier: Apache-2.0

/// The meter's images by key, at most a fixed number, the least recently used going first (spike S5 §6.3).
///
/// There are some thousands of possible pictures but an ordinary day uses few, so a few dozen images keep the ones
/// in use, and finding "the same picture" is a lookup.
struct MeterImageCache<Image> {
    /// The most images kept.
    let limit: Int

    private var images: [MeterImageKey: Image] = [:]

    /// The keys held, least recently used first.
    private var order: [MeterImageKey] = []

    /// Makes an empty cache that keeps at most `limit` images, and always at least one.
    init(limit: Int) {
        self.limit = max(1, limit)
    }

    /// How many images are kept.
    var count: Int {
        images.count
    }

    /// The image for a key: the one kept, or a new one from `make`, which is then kept in place of the least
    /// recently used when the cache is full.
    mutating func image(for key: MeterImageKey, make: () -> Image) -> Image {
        if let image = images[key] {
            order.removeAll { $0 == key }
            order.append(key)
            return image
        }
        if images.count >= limit, !order.isEmpty {
            images[order.removeFirst()] = nil
        }
        let image = make()
        images[key] = image
        order.append(key)
        return image
    }
}
