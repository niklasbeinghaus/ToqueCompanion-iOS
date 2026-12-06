import Foundation

/// Lenient reading, the same rule as the Android client (COMPANION.md §1): a field that is absent, null or of
/// the wrong type takes its default and never fails the object around it. Unknown keys are ignored.
extension KeyedDecodingContainer {
    func value<T: Decodable>(_ key: Key, _ fallback: T) -> T {
        (try? decodeIfPresent(T.self, forKey: key)) ?? fallback
    }

    func optional<T: Decodable>(_ key: Key) -> T? {
        try? decodeIfPresent(T.self, forKey: key)
    }

    /// An array that drops the elements that do not decode (the Kotlin reader does `mapNotNull`).
    func array<T: Decodable>(_ key: Key) -> [T] {
        (try? decodeIfPresent(LossyArray<T>.self, forKey: key))?.items ?? []
    }
}

struct LossyArray<Element: Decodable>: Decodable {
    let items: [Element]

    init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var items: [Element] = []
        while !container.isAtEnd {
            // Slot never throws, so each element is consumed even when it is malformed.
            let slot = try container.decode(Slot.self)
            if let item = slot.value { items.append(item) }
        }
        self.items = items
    }

    private struct Slot: Decodable {
        let value: Element?

        init(from decoder: Decoder) throws {
            value = try? Element(from: decoder)
        }
    }
}
