import AppKit

// Recovery files are deliberately independent of the Markdown writer. A failed
// conversion is exactly when its output cannot be trusted as the only copy.
enum Recovery {
    static let domain = Bundle.main.bundleIdentifier ?? "com.local.editmdformac"
    static var directory: URL {
        #if ARCHITECTURE_SMOKE
        return FileManager.default.temporaryDirectory.appendingPathComponent("EditMDTests-\(ProcessInfo.processInfo.processIdentifier)")
        #else
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(domain).appendingPathComponent("Recovery")
        #endif
    }

    static func file(_ id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString + ".json")
    }

    // Serialize writes and removals so a slow checkpoint cannot resurrect a
    // file after Save. Each document session owns only its own UUID.
    static let queue = DispatchQueue(label: "EditMD.Recovery", qos: .utility)
    static func write(_ data: Data, id: UUID) async throws {
        try await withCheckedThrowingContinuation { (reply: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                            attributes: [.posixPermissions: 0o700])
                    try data.write(to: file(id), options: .atomic)
                    reply.resume()
                } catch { reply.resume(throwing: error) }
            }
        }
    }

    static func remove(_ id: UUID) {
        queue.async { try? FileManager.default.removeItem(at: file(id)) }
    }

    @MainActor static func showStorage() {
        let alert = NSAlert()
        alert.messageText = "Storage & Recovery"
        alert.informativeText = """
        Recovery copies (JSON with text and editor data)
        \(directory.path)

        Open Draft restores a separate editable document. Export Text extracts its readable text. After a crash, check your work before removing old copies in Finder. Deleting a copy can erase unsaved edits.

        Sleeping tab state (history, cursor and layout)
        \(TabCache.directory.path)
        Cleared on close. Quit the app before removing old sessions.

        Preferences use macOS UserDefaults (\(domain)). WebKit manages its own cache. Styles and optional column widths live in the Markdown file.
        """
        alert.addButton(withTitle: "Done")
        alert.addButton(withTitle: "Show in Finder")
        alert.addButton(withTitle: "Open Draft…")
        alert.addButton(withTitle: "Export Text…")
        let choice = alert.runModal()
        guard choice != .alertFirstButtonReturn else { return }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            if choice == .alertSecondButtonReturn { NSWorkspace.shared.open(directory); return }
            let panel = NSOpenPanel()
            panel.directoryURL = directory
            panel.allowedContentTypes = [.json]
            guard panel.runModal() == .OK, let url = panel.url else { return }
            let data = try Data(contentsOf:url)
            guard let record = try JSONSerialization.jsonObject(with:data) as? [String:Any],
                  let text = record["text"] as? String else { throw CocoaError(.fileReadCorruptFile) }
            if choice == .alertThirdButtonReturn {
                guard url.deletingLastPathComponent().resolvingSymlinksInPath().path == directory.resolvingSymlinksInPath().path,
                      record["mode"] as? String == "source" || record["model"] != nil else { throw CocoaError(.fileReadCorruptFile) }
                WindowManager.shared.newDocument(tab:true,record:record,json:String(decoding:data,as:UTF8.self))
                return
            }
            let save = NSSavePanel()
            save.nameFieldStringValue = "Recovered.txt"
            save.allowedContentTypes = [.plainText]
            guard save.runModal() == .OK, let output = save.url else { return }
            try text.write(to: output, atomically: true, encoding: .utf8)
        } catch { NSAlert(error: error).runModal() }
    }
}
