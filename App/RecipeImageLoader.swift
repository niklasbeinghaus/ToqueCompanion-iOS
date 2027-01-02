import SwiftUI
import ToqueKit
import UIKit

/// Loads recipe images through the authenticated client. Memory cache (`NSCache`, by recipe id), disk cache under
/// `Caches/recipe-images`, at most four downloads at once. A row that scrolls away cancels its load.
/// The 4 MiB cap is enforced by the client; an over-size or missing image is a failure, shown as a placeholder.
@MainActor
final class RecipeImageLoader {
    static let shared = RecipeImageLoader()

    private let memory = NSCache<NSString, UIImage>()
    private let gate = DownloadGate(limit: 4)

    init() {
        memory.countLimit = 120
    }

    /// The image of a recipe, from memory, then disk, then the robot. Nil when there is none or it cannot be read.
    func image(for id: String, client: ToqueClient) async -> UIImage? {
        let key = id as NSString
        if let cached = memory.object(forKey: key) { return cached }
        if let disk = Self.readDisk(id), let image = UIImage(data: disk) {
            memory.setObject(image, forKey: key)
            return image
        }
        await gate.acquire()
        defer { Task { await gate.release() } }
        try? Task.checkCancellation()
        guard !Task.isCancelled else { return nil }
        do {
            let (data, _) = try await client.recipeImage(id)
            guard let image = UIImage(data: data) else { return nil }
            Self.writeDisk(data, id: id)
            memory.setObject(image, forKey: key)
            return image
        } catch {
            return nil
        }
    }

    /// Gives the pictures of one robot back: the memory cache and the disk cache. Used when the paired robot changes.
    func clear() {
        memory.removeAllObjects()
        if let directory = Self.directory { try? FileManager.default.removeItem(at: directory) }
    }

    // MARK: Disk

    private static var directory: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("recipe-images", isDirectory: true)
    }

    /// A file name from the id only: ids may hold characters a path must not.
    private static func fileURL(_ id: String) -> URL? {
        let safe = Data(id.utf8).base64EncodedString()
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "+", with: "-")
        return directory?.appendingPathComponent(safe)
    }

    private static func readDisk(_ id: String) -> Data? {
        guard let url = fileURL(id) else { return nil }
        return try? Data(contentsOf: url)
    }

    private static func writeDisk(_ data: Data, id: String) {
        guard let dir = directory, let url = fileURL(id) else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}

/// A counting gate: at most `limit` holders at once, FIFO.
actor DownloadGate {
    private let limit: Int
    private var active = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(limit: Int) { self.limit = limit }

    func acquire() async {
        if active < limit {
            active += 1
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }

    func release() {
        if waiting.isEmpty {
            active -= 1
        } else {
            waiting.removeFirst().resume()
        }
    }
}

/// One recipe thumbnail: placeholder while loading, the image, or a plain failure symbol. Cancels with the view.
struct RecipeThumbnail: View {
    let recipeId: String
    let hasImage: Bool
    let client: ToqueClient
    var side: CGFloat? = 64
    var height: CGFloat? = nil

    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Theme.surface
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                } else if failed || !hasImage {
                    Image(systemName: "fork.knife")
                        .font(.title3)
                        .foregroundStyle(Theme.secondary)
                } else {
                    ProgressView()
                        .tint(Theme.secondary)
                }
            }
        }
        .frame(width: side, height: height ?? side)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .task(id: recipeId) {
            guard hasImage else { return }
            let loaded = await RecipeImageLoader.shared.image(for: recipeId, client: client)
            if Task.isCancelled { return }
            image = loaded
            failed = loaded == nil
        }
        .accessibilityHidden(true)
    }
}
