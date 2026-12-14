import Foundation

/// The serial actor owns all avatar file I/O and image preparation. Only Data
/// crosses the actor boundary; SwiftUI creates the small display UIImage itself.
actor ProfileAvatarStore {
    static let shared = ProfileAvatarStore()

    func load() -> Data? {
        guard let url = try? avatarURL() else { return nil }
        return try? Data(contentsOf: url)
    }

    func save(_ data: Data) throws {
        try Task.checkCancellation()
        let url = try avatarURL(create: true)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true,
            attributes: nil
        )
        try data.write(to: url, options: .atomic)
    }

    func prepare(_ data: Data) throws -> Data {
        try Task.checkCancellation()
        let prepared = try ProfileAvatarImageProcessor.prepare(data)
        try Task.checkCancellation()
        return prepared
    }

    private func avatarURL(create: Bool = false) throws -> URL {
        try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: create
        )
        .appendingPathComponent("Profile", isDirectory: true)
        .appendingPathComponent("avatar.jpg")
    }
}
