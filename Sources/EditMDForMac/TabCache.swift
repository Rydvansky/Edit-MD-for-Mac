import Foundation

// Only selection, history and layout go into Caches. Never rely on a cache
// file as the sole copy of a document. Each process cleans up its own folder.
enum TabCache {
    static let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(Recovery.domain).appendingPathComponent("Sessions")
    static let folder = directory.appendingPathComponent(String(ProcessInfo.processInfo.processIdentifier))
    static func file(_ id: UUID) -> URL { folder.appendingPathComponent(id.uuidString + ".json") }

    static func cleanStale() {
        let fm = FileManager.default
        for url in (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [] {
            guard let pid = Int32(url.lastPathComponent), pid > 0,
                  kill(pid, 0) != 0, errno == ESRCH else { continue }
            // Never recursively remove an unknown directory in the cache.
            for item in (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? [] {
                guard item.pathExtension == "json", UUID(uuidString: item.deletingPathExtension().lastPathComponent) != nil,
                      (try? item.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
                try? fm.removeItem(at: item)
            }
            _ = rmdir(url.path)
        }
    }

    static func save(_ data: String, id: UUID) async throws {
        try await Task.detached(priority: .utility) {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                     attributes: [.posixPermissions: 0o700])
            try data.write(to: file(id), atomically: true, encoding: .utf8)
        }.value
    }
    static func clear(_ id: UUID) {
        try? FileManager.default.removeItem(at: file(id))
        _ = rmdir(folder.path)
    }
}
