import CryptoKit
import Foundation
import os

/// Stories and pictures kept on the phone so the library reads with no network.
/// Files live in Application Support, which iOS doesn't purge like Caches.
actor StoryShelf {
    static let shared = StoryShelf(root: URL.applicationSupportDirectory.appending(path: "Shelf", directoryHint: .isDirectory))

    private let storiesDirectory: URL
    private let imagesDirectory: URL
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private static let log = Logger(subsystem: "com.fotiventures.moonstitch", category: "shelf")

    init(root: URL) {
        storiesDirectory = root.appending(path: "stories", directoryHint: .isDirectory)
        imagesDirectory = root.appending(path: "images", directoryHint: .isDirectory)
    }

    private func save(_ story: StoryDTO) {
        write(try? encoder.encode(story), to: storyFile(story.id))
    }

    /// Saves the story and every picture it has so far. A picture that fails to download is
    /// fetched again the next time the story is opened.
    func keep(_ story: StoryDTO, fetchImage: (String) async throws -> Data) async {
        save(story)
        for path in story.pages.compactMap(\.imageUrl) where image(path: path) == nil {
            do {
                saveImage(try await fetchImage(path), path: path)
            } catch {
                Self.log.error("couldn't keep a picture: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func story(id: String) -> StoryDTO? {
        guard let data = try? Data(contentsOf: storyFile(id)) else { return nil }
        return try? decoder.decode(StoryDTO.self, from: data)
    }

    /// Newest first, shaped like the server's list so the library shows them the same way.
    func summaries() -> [StorySummaryDTO] {
        allStories()
            .sorted { $0.createdAt > $1.createdAt }
            .map { story in
                StorySummaryDTO(id: story.id, title: story.title, theme: story.theme, createdAt: story.createdAt,
                                coverUrl: story.pages.min { $0.index < $1.index }?.imageUrl)
            }
    }

    /// Drops every story the server no longer lists: deleted, reported, or past the Free library limit.
    func keepOnly(ids: Set<String>) {
        for story in allStories() where !ids.contains(story.id) { remove(story) }
    }

    func remove(id: String) {
        guard let story = story(id: id) else { return }
        remove(story)
    }

    func image(path: String) -> Data? {
        try? Data(contentsOf: imageFile(path))
    }

    private func saveImage(_ data: Data, path: String) {
        write(data, to: imageFile(path))
    }

    private func remove(_ story: StoryDTO) {
        for path in story.pages.compactMap(\.imageUrl) { delete(imageFile(path)) }
        delete(storyFile(story.id))
    }

    private func allStories() -> [StoryDTO] {
        let files = (try? FileManager.default.contentsOfDirectory(at: storiesDirectory, includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { file in
            guard let data = try? Data(contentsOf: file) else { return nil }
            return try? decoder.decode(StoryDTO.self, from: data)
        }
    }

    private func storyFile(_ id: String) -> URL {
        storiesDirectory.appending(path: "\(Self.fileName(id)).json")
    }

    private func imageFile(_ path: String) -> URL {
        imagesDirectory.appending(path: Self.fileName(path))
    }

    /// Ids and paths come from the server, so hash them rather than trust them as file names.
    private static func fileName(_ key: String) -> String {
        SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private func write(_ data: Data?, to file: URL) {
        guard let data else { return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            Self.log.error("couldn't save \(file.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    private func delete(_ file: URL) {
        do {
            try FileManager.default.removeItem(at: file)
        } catch CocoaError.fileNoSuchFile {
            return
        } catch {
            Self.log.error("couldn't delete \(file.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }
}
