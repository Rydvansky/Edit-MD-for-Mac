import AppKit
import SwiftUI

#if !ARCHITECTURE_SMOKE
@main
struct EditMDForMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            DocumentWindowView()
                .onAppear {
                    appDelegate.openStartupArgumentsIfNeeded()
                }
        }
        .commands {
            DocumentCommands()
        }
    }
}

#endif

struct DocumentWindowView: View {
    @StateObject private var store: DocumentStore
    @AppStorage("appearanceMode") private var appearanceModeRaw = AppearanceMode.system.rawValue

    init(store: DocumentStore? = nil) {
        _store = StateObject(wrappedValue: store ?? DocumentStore())
    }

    private var appearanceMode: AppearanceMode {
        AppearanceMode(rawValue: appearanceModeRaw) ?? .system
    }

    var body: some View {
        ContentView()
            .environmentObject(store)
            .focusedSceneValue(\.documentStore, store)
            // Declarative window title — the WindowGroup scene owns
            // NSWindow.title and re-asserts it on state updates, so an
            // imperative set from a representable loses the race (the prior bug:
            // title showed only the default, no file name). Binding it through
            // .navigationTitle makes SwiftUI itself write the title on every
            // store change. Inert inside AppKit-hosted windows, where
            // WindowTitleSync's imperative set covers save-as renames.
            .navigationTitle(store.windowTitle)
            .background(WindowRegistrationView(store: store))
            .preferredColorScheme(appearanceMode.colorScheme)
            .frame(minWidth: 940, minHeight: 620)
    }
}

@MainActor
struct DocumentCommands: Commands {
    @FocusedValue(\.markdownHelpVisible) private var markdownHelpVisible

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Storage & Recovery…") { Recovery.showStorage() }
        }
        CommandGroup(replacing: .newItem) {
            Button("New Tab") { WindowManager.shared.newDocument(tab:true) }
                .keyboardShortcut("t", modifiers:.command)
            Button("New Window") { WindowManager.shared.newDocument(tab:false) }
                .keyboardShortcut("n", modifiers:.command)
            Button("Open…") { WindowManager.shared.openPanel() }
                .keyboardShortcut("o", modifiers: .command)
            Button("Open from Clipboard") {
                NativeDocumentActions.openFromClipboardPath(store: WindowManager.shared.activeStore)
            }
            ActiveDocumentMenu(section: .file)
        }

        CommandGroup(after: .pasteboard) {
            ActiveDocumentMenu(section: .edit)
        }

        CommandGroup(after: .toolbar) {
            ActiveDocumentMenu(section: .view)
            Menu("Appearance") {
                AppearanceModeMenuItems()
            }
        }

        CommandGroup(after: .windowArrangement) {
            Menu("Select Tab") {
                ForEach(1...9, id: \.self) { number in
                    Button("Tab \(number)") { WindowManager.shared.selectTab(number) }
                        .keyboardShortcut(KeyEquivalent(Character(String(number))), modifiers:.command)
                }
            }
        }

        CommandGroup(replacing: .help) {
            Button("Markdown Guide") {
                markdownHelpVisible?.wrappedValue = true
            }
            .keyboardShortcut("/", modifiers: .command)
        }
    }
}

// Commands can be built before the window registers. Observe both the
// selected tab and its asynchronous load, including AppKit-hosted windows.
private struct ActiveDocumentMenu: View {
    enum Section { case file, edit, view }
    let section: Section
    @ObservedObject private var windows = WindowManager.shared
    var body: some View {
        if let store = windows.activeStore {
            DocumentMenuItems(store: store, section: section)
        }
    }
}

private struct DocumentMenuItems: View {
    @ObservedObject var store: DocumentStore
    let section: ActiveDocumentMenu.Section
    var body: some View {
        switch section {
        case .file:
            Button("Save") {
                store.save()
            }
            .keyboardShortcut("s", modifiers: .command)
            .disabled(!store.canSave)

            Button("Save As…") {
                store.saveAs()
            }
            .keyboardShortcut("s", modifiers: [.command, .shift])
            .disabled(!store.canSave)

            Divider()

            Button("Duplicate") { store.menuAction("duplicate") }
                .disabled(store.fileURL == nil)
            Button("Show in Finder") { store.menuAction("openInFinder") }
                .disabled(store.fileURL == nil)
            Menu("Export") {
                Button("Clean Markdown…") { store.exportCleanMarkdown() }
                Button("HTML…") { store.menuAction("exportHtml") }
                Button("PDF…") { store.menuAction("exportPdf") }
            }
            .disabled(store.isEmptyState)
            Toggle("Remember Column Widths in Document", isOn:Binding(
                get:{ store.remembersWidths }, set:{ _ in store.toggleWidths() }))
                .disabled(store.isEmptyState)
            Divider()
            Button("Increase Font Size") {
                store.adjustFont(by: 1)
            }
            .keyboardShortcut("+", modifiers: .command)
            .disabled(store.isEmptyState)

            Button("Decrease Font Size") {
                store.adjustFont(by: -1)
            }
            .keyboardShortcut("-", modifiers: .command)
            .disabled(store.isEmptyState)
        case .edit:
            Button("Copy Page Content") { store.menuAction("copyContent") }
                .disabled(store.isEmptyState)
            Button("Copy File Path") { store.menuAction("copyFilePath") }
                .disabled(store.fileURL == nil)
            Divider()
            Button("Find in Page…") { store.menuAction("find") }
                .keyboardShortcut("f", modifiers: .command)
                .disabled(store.isEmptyState)
        case .view:
            Toggle("Read Only", isOn: Binding(get: { store.readOnly }, set: { _ in store.menuAction("readOnly") }))
                .disabled(store.isEmptyState || store.isLoading)
        }
    }
}

/// Radio-style System / Light / Dark items. Writes the same `appearanceMode`
/// UserDefaults key the windows read via @AppStorage, so every window's
/// AppearanceBridge / preferredColorScheme updates immediately.
private struct AppearanceModeMenuItems: View {
    @AppStorage("appearanceMode") private var appearanceModeRaw = AppearanceMode.system.rawValue

    var body: some View {
        ForEach(AppearanceMode.allCases) { mode in
            Button {
                appearanceModeRaw = mode.rawValue
            } label: {
                if appearanceModeRaw == mode.rawValue {
                    Label(mode.title, systemImage: "checkmark")
                } else {
                    Text(mode.title)
                }
            }
        }
    }
}

struct FocusedDocumentStoreKey: FocusedValueKey {
    typealias Value = DocumentStore
}

struct MarkdownHelpVisibleKey: FocusedValueKey {
    typealias Value = Binding<Bool>
}

extension FocusedValues {
    var documentStore: DocumentStore? {
        get { self[FocusedDocumentStoreKey.self] }
        set { self[FocusedDocumentStoreKey.self] = newValue }
    }

    var markdownHelpVisible: Binding<Bool>? {
        get { self[MarkdownHelpVisibleKey.self] }
        set { self[MarkdownHelpVisibleKey.self] = newValue }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var didOpenStartupArguments = false
    private var isConfirmingTermination = false

    func openStartupArgumentsIfNeeded() {
        guard !didOpenStartupArguments else { return }
        didOpenStartupArguments = true

        let urls = CommandLine.arguments
            .dropFirst()
            .map(URL.init(fileURLWithPath:))

        guard !urls.isEmpty else { return }
        WindowManager.shared.open(urls: urls, useActiveEmptyWindow: true)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        WindowManager.shared.startMemoryManagement()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        WindowManager.shared.open(urls: urls, useActiveEmptyWindow: true)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !isConfirmingTermination else { return .terminateLater }
        isConfirmingTermination = true
        Task { @MainActor in
            let approved = await WindowManager.shared.confirmTermination()
            isConfirmingTermination = false
            sender.reply(toApplicationShouldTerminate: approved)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        WindowManager.shared.cleanSessions()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

@MainActor
final class WindowManager: NSObject, NSWindowDelegate, ObservableObject {
    static let shared = WindowManager()

    private struct WeakWindow {
        weak var value: NSWindow?
    }

    private struct WeakStore {
        weak var value: DocumentStore?
    }

    private var retainedDocumentWindows: [ObjectIdentifier: NSWindow] = [:]
    private var closingDocumentWindows: [ObjectIdentifier: NSWindow] = [:]
    private var registeredWindowIDs = Set<ObjectIdentifier>()
    private var windowsByID: [ObjectIdentifier: WeakWindow] = [:]
    private var storesByID: [ObjectIdentifier: WeakStore] = [:]
    @Published private(set) var activeStore: DocumentStore?
    // Reserve the URL synchronously. Finder can deliver another open before
    // the first asynchronous disk read or SwiftUI registration completes.
    private var opening: [ObjectIdentifier: URL] = [:]
    private var pendingCloseIDs = Set<ObjectIdentifier>()

    private var lastActive = [ObjectIdentifier:Date]()
    private var sleepTimer: Timer?
    private var pressure: DispatchSourceMemoryPressure?

    func startMemoryManagement() {
        TabCache.cleanStale()
        sleepTimer = Timer.scheduledTimer(withTimeInterval:15,repeats:true) { [weak self] _ in
            Task { @MainActor in await self?.sleepBackgroundTabs() }
        }
        let source = DispatchSource.makeMemoryPressureSource(eventMask:[.warning,.critical],queue:.main)
        source.setEventHandler { [weak self] in
            Task { @MainActor in await self?.sleepBackgroundTabs(pressure:true) }
        }
        source.resume()
        pressure = source
    }

    func sleepBackgroundTabs(pressure: Bool = false) async {
        for (id,entry) in storesByID {
            guard let store = entry.value, let window = windowsByID[id]?.value,
                  pressure || Date().timeIntervalSince(lastActive[id] ?? .distantPast) >= 60 else { continue }
            await store.sleepIfHidden { [weak self] in
                guard let self, registeredWindowIDs.contains(id), !pendingCloseIDs.contains(id),
                      let group = window.tabGroup, let selected = group.selectedWindow,
                      selected !== window else { return false }
                if pressure { return true }
                // One warm background tab per window keeps quick switches fast.
                let standby = group.windows.filter { $0 !== selected }.max {
                    (self.lastActive[ObjectIdentifier($0)] ?? .distantPast) < (self.lastActive[ObjectIdentifier($1)] ?? .distantPast)
                }
                return standby !== window
            }
        }
    }

    #if ARCHITECTURE_SMOKE
    func storeForTest(_ window: NSWindow) -> DocumentStore? { storesByID[ObjectIdentifier(window)]?.value }
    #endif

    func cleanSessions() {
        for entry in storesByID.values {
            if let store = entry.value { TabCache.clear(store.documentID) }
        }
    }

    func selectTab(_ number: Int) {
        guard let group = NSApp.keyWindow?.tabGroup, group.windows.indices.contains(number-1) else { return }
        let window = group.windows[number-1]
        group.selectedWindow = window
        window.makeKeyAndOrderFront(nil)
        storesByID[ObjectIdentifier(window)]?.value?.wake()
    }

    func newDocument(tab: Bool, record: [String:Any]? = nil, json: String = "") {
        let store = DocumentStore()
        if let record { store.loadDraft(record,json:json) } else { store.startUntitled() }
        let anchor = tab ? storesByID.first(where: { $0.value.value === activeStore }).flatMap { windowsByID[$0.key]?.value } : nil
        _ = openNewWindow(url:URL(fileURLWithPath:store.currentFileName),store:store,anchor:anchor)
    }

    func register(window: NSWindow, store: DocumentStore) {
        let id = ObjectIdentifier(window)
        windowsByID[id] = WeakWindow(value: window)
        storesByID[id] = WeakStore(value: store)

        if !registeredWindowIDs.contains(id) {
            registeredWindowIDs.insert(id)
            lastActive[id] = Date()
            window.tabbingIdentifier = "EditMD.Document"
            window.tabbingMode = .preferred
            window.delegate = self
            NotificationCenter.default.addObserver(self,selector:#selector(windowResignedKey(_:)),
                                                   name:NSWindow.didResignKeyNotification,object:window)
            NotificationCenter.default.addObserver(self,selector:#selector(windowVisibilityChanged(_:)),
                                                   name:NSWindow.didChangeOcclusionStateNotification,object:window)
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(windowBecameKey(_:)),
                name: NSWindow.didBecomeKeyNotification,
                object: window
            )
        }

        if activeStore !== store && (window.isKeyWindow || activeStore == nil) {
            activeStore = store
        }

        closeExtraEmptyWindowsSoon()
    }

    func openPanel(from store: DocumentStore? = nil) {
        let targetStore = store ?? activeStore

        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.markdown, .plainText]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.message = "Choose one or more Markdown files to open."
        panel.prompt = "Open"

        guard panel.runModal() == .OK else { return }
        open(urls: panel.urls, useActiveEmptyWindow: true, preferredStore: targetStore)
    }

    func open(urls: [URL], useActiveEmptyWindow: Bool, preferredStore: DocumentStore? = nil) {
        let markdownURLs = urls.filter(DocumentStore.looksLikeMarkdown)
        guard !markdownURLs.isEmpty else {
            preferredStore?.showError("No Markdown file found.", recovery: "Choose a file ending in .md, .markdown, .mdown, .mkd, or .txt.")
            return
        }

        let target = preferredStore ?? activeStore
        var anchor = storesByID.first(where: { $0.value.value === target }).flatMap { windowsByID[$0.key]?.value }
        for url in markdownURLs {
            if let existing = windowForFile(url) {
                if existing.isMiniaturized { existing.deminiaturize(nil) }
                existing.tabGroup?.selectedWindow = existing
                existing.makeKeyAndOrderFront(nil)
                storesByID[ObjectIdentifier(existing)]?.value?.wake()
                NSApp.activate(ignoringOtherApps: true)
                anchor = existing
                continue
            }
            let store: DocumentStore
            let window: NSWindow
            if useActiveEmptyWindow, let target, target.isEmptyState, let current = anchor,
               storesByID[ObjectIdentifier(current)]?.value === target, opening[ObjectIdentifier(current)] == nil {
                store = target
                window = current
            } else {
                store = DocumentStore()
                store.deferFirstPage()
                window = openNewWindow(url: url, store: store, anchor: anchor)
            }
            let id = ObjectIdentifier(window)
            opening[id] = url
            Task { @MainActor in
                defer { opening[id] = nil }
                guard registeredWindowIDs.contains(id) else { return }
                await store.open(url)
                if window.tabGroup?.selectedWindow == nil || window.tabGroup?.selectedWindow === window || store.error != nil {
                    store.wake()
                }
            }
            anchor = window
        }
        closeExtraEmptyWindowsSoon()
    }

    func windowForFile(_ url: URL) -> NSWindow? {
        for (id, entry) in storesByID {
            guard let file = opening[id] ?? entry.value?.fileURL,
                  DocumentStore.sameFile(file, url), let window = windowsByID[id]?.value else { continue }
            return window
        }
        return nil
    }

    private func openNewWindow(url: URL, store: DocumentStore, anchor: NSWindow?) -> NSWindow {
        let view = DocumentWindowView(store: store)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1100, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "\(url.lastPathComponent) — Edit MD for Mac"
        window.isReleasedWhenClosed = false
        window.center()
        window.contentView = NSHostingView(rootView: view)
        retainedDocumentWindows[ObjectIdentifier(window)] = window
        register(window: window, store: store)
        if anchor == nil { window.tabbingMode = .disallowed }
        if let anchor {
            if anchor.isMiniaturized { anchor.deminiaturize(nil) }
            anchor.addTabbedWindow(window, ordered: .above)
        }
        window.makeKeyAndOrderFront(nil)
        window.tabbingMode = .preferred
        return window
    }

    func closeExtraEmptyWindowsSoon() {
        Task { @MainActor in
            await Task.yield()
            closeExtraEmptyWindows()
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        let id = ObjectIdentifier(window)
        let closingStore = storesByID[id]?.value
        lastActive[id] = nil
        closingStore?.detachSession()

        if let retainedWindow = retainedDocumentWindows.removeValue(forKey: id) {
            closingDocumentWindows[id] = retainedWindow
            releaseClosedWindowLater(id)
        }

        opening[id] = nil
        registeredWindowIDs.remove(id)
        windowsByID[id] = nil
        storesByID[id] = nil

        if let closingStore, activeStore === closingStore {
            activeStore = storesByID.values.compactMap(\.value).first
        }

        NotificationCenter.default.removeObserver(self, name: nil, object: window)
        cleanupReleasedWindows()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        let id = ObjectIdentifier(sender)
        guard !pendingCloseIDs.contains(id) else { return false }
        guard let store = storesByID[id]?.value else { return true }
        pendingCloseIDs.insert(id)
        Task { @MainActor in
            let approved = await store.confirmDiscardIfNeeded()
            pendingCloseIDs.remove(id)
            if approved { sender.close() }
        }
        return false
    }

    func confirmTermination() async -> Bool {
        let stores = storesByID.values.compactMap(\.value)
        for store in stores {
            guard await store.confirmDiscardIfNeeded() else {
                stores.forEach { $0.resumeEditing() }
                return false
            }
        }
        return true
    }

    @objc private func windowResignedKey(_ notification: Notification) {
        // Count inactivity from leaving a tab, even after a long editing session.
        if let window = notification.object as? NSWindow { lastActive[ObjectIdentifier(window)] = Date() }
    }

    // A tab may be detached into a visible window without becoming key.
    @objc private func windowVisibilityChanged(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window.occlusionState.contains(.visible),
              window.tabGroup?.selectedWindow == nil || window.tabGroup?.selectedWindow === window else { return }
        storesByID[ObjectIdentifier(window)]?.value?.wake()
    }

    @objc private func windowBecameKey(_ notification: Notification) {
        guard
            let window = notification.object as? NSWindow,
            let store = storesByID[ObjectIdentifier(window)]?.value
        else { return }

        activeStore = store
        lastActive[ObjectIdentifier(window)] = Date()
        store.wake()
    }

    private func closeExtraEmptyWindows() {
        cleanupReleasedWindows()

        let hasOpenDocument = storesByID.values.contains { weakStore in
            guard let store = weakStore.value else { return false }
            return !store.isEmptyState
        }

        guard hasOpenDocument else { return }

        let emptyWindows = storesByID.compactMap { id, weakStore -> NSWindow? in
            guard
                let store = weakStore.value,
                store.isEmptyState, opening[id] == nil, store.error == nil,
                !store.isLoading,
                let window = windowsByID[id]?.value
            else { return nil }

            return window
        }

        for window in emptyWindows {
            // Even an apparently empty editor may have an undelivered edit.
            // Use the same snapshot/confirmation path as a user-initiated close.
            window.performClose(nil)
        }
    }

    private func cleanupReleasedWindows() {
        windowsByID = windowsByID.filter { $0.value.value != nil }
        storesByID = storesByID.filter { $0.value.value != nil }
        registeredWindowIDs = registeredWindowIDs.filter { windowsByID[$0]?.value != nil }
    }

    private func releaseClosedWindowLater(_ id: ObjectIdentifier) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            closingDocumentWindows[id] = nil
        }
    }
}

struct WindowRegistrationView: NSViewRepresentable {
    let store: DocumentStore

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        register(from: view)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        register(from: view)
    }

    private func register(from view: NSView) {
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            WindowManager.shared.register(window: window, store: store)
        }
    }
}
