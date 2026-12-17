import AppKit
import WebKit

// Run this test in isolation. WebKit helpers are XPC services, so report
// newly appearing WebContent PIDs separately from the native process.
@main
struct TabMemory {
    static func resident() throws -> [Int:Int] {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath:"/bin/ps")
        p.arguments = ["-axo","pid=,rss=,comm="]
        p.standardOutput = pipe
        try p.run()
        let lines = String(decoding:pipe.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self)
        p.waitUntilExit()
        var values=[Int:Int]()
        for line in lines.split(separator:"\n") {
            let fields=line.split(separator:" ",maxSplits:2,omittingEmptySubsequences:true)
            guard fields.count==3,let pid=Int(fields[0]),let rss=Int(fields[1]),
                  pid==Int(getpid()) || fields[2].contains("WebKit.WebContent") else { continue }
            values[pid]=rss
        }
        return values
    }
    @MainActor static func main() {
        let app=NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
                defer { try? FileManager.default.removeItem(at:root) }
                let manager=WindowManager.shared
                let base=try resident()
                var docs=[DocumentStore]()
                @MainActor func measure(_ name:String) throws {
                    let current=try resident()
                    let helpers=current.filter { base[$0.key]==nil && $0.key != Int(getpid()) }
                    print(name,"native MiB",(current[Int(getpid())] ?? 0)/1024,"new WebContent",helpers.count,
                          "RSS MiB",helpers.values.reduce(0,+)/1024,"sleeping",docs.filter({ $0.sleeping }).count)
                    fflush(stdout)
                }
                try measure("empty")
                let demo=try String(contentsOfFile:"markdown_demo.md",encoding:.utf8)
                let count=Int(CommandLine.arguments.dropFirst().first ?? "5") ?? 5
                if CommandLine.arguments.contains("--cycles") {
                    let url=root.appendingPathComponent("Cycle.md")
                    try demo.write(to:url,atomically:true,encoding:.utf8)
                    for i in 1...count {
                        manager.open(urls:[url],useActiveEmptyWindow:true)
                        guard let window=manager.windowForFile(url),let store=manager.storeForTest(window) else { throw Failure("cycle registration") }
                        var ready=false
                        for _ in 0..<120 {
                            if let bridge=store.testBridge,try await bridge.snapshot(lock:false)?.markdown == demo { ready=true;break }
                            try await Task.sleep(nanoseconds:50_000_000)
                        }
                        guard ready else { throw Failure("cycle load") }
                        window.performClose(nil)
                        for _ in 0..<100 {
                            if manager.windowForFile(url)==nil {break}
                            try await Task.sleep(nanoseconds:30_000_000)
                        }
                        guard manager.windowForFile(url)==nil else { throw Failure("cycle close") }
                        if i%10==0 {try measure("cycle \(i)")}
                    }
                    try await Task.sleep(nanoseconds:4_000_000_000)
                    try measure("after closing")
                    print("PASS: repeated open and close")
                    exit(0)
                }
                if CommandLine.arguments.contains("--batch") {
                    let urls = try (1...count).map { i in
                        let url=root.appendingPathComponent("Batch-\(i).md")
                        try demo.write(to:url,atomically:true,encoding:.utf8)
                        return url
                    }
                    manager.open(urls:urls,useActiveEmptyWindow:true)
                    try await Task.sleep(nanoseconds:3_000_000_000)
                    docs=urls.compactMap { manager.windowForFile($0).flatMap { manager.storeForTest($0) } }
                    try measure("batch")
                    guard docs.count==count,docs.filter({ $0.deferred }).count==count-1,docs.last?.testBridge?.webView != nil
                        else { throw Failure("batch created extra views") }
                    manager.open(urls:[urls[0]],useActiveEmptyWindow:true)
                    try await Task.sleep(nanoseconds:1_500_000_000)
                    guard let bridge=docs[0].testBridge,try await bridge.snapshot(lock:false)?.markdown == demo
                        else { throw Failure("deferred page missing") }
                    try measure("select first")
                    print("PASS: lazy batch and first selection")
                    exit(0)
                }
                for i in 1...count {
                    let url=root.appendingPathComponent("Document-\(i).md")
                    try demo.write(to:url,atomically:true,encoding:.utf8)
                    manager.open(urls:[url],useActiveEmptyWindow:true)
                    guard let window=manager.windowForFile(url),let store=manager.storeForTest(window) else { throw Failure("registration") }
                    docs.append(store)
                    for _ in 0..<150 {
                        if !store.isLoading, store.fileURL==url, let bridge=store.testBridge, let _=try? await bridge.snapshot(lock:false) {break}
                        try await Task.sleep(nanoseconds:100_000_000)
                    }
                    guard let view=store.testBridge?.webView else { throw Failure("WebKit missing") }
                    if i==1 {
                        _=try await view.evaluateJavaScript("window.__mdEditorBridge.getEditor().commands.insertContentAt(1,'Sleep edit ')")
                    }
                    if [1,5,20].contains(i){try measure("open \(i)")}
                }
                if count >= 20 {
                    // Let the idle threshold expire, then exercise the normal
                    // sweep before simulating the system pressure callback.
                    try await Task.sleep(nanoseconds:61_000_000_000)
                    await manager.sleepBackgroundTabs()
                    try await Task.sleep(nanoseconds:3_000_000_000)
                    try measure("idle")
                    guard docs.filter({ $0.sleeping }).count==count-2 else {throw Failure("standby count")}
                }
                await manager.sleepBackgroundTabs(pressure:true)
                try await Task.sleep(nanoseconds:3_000_000_000)
                try measure("pressure")
                guard docs.filter({ $0.sleeping }).count==count-1,docs[0].testBridge?.webView==nil else { throw Failure("unreleased hidden tabs") }
                let first=docs[0]
                manager.open(urls:[first.fileURL!],useActiveEmptyWindow:true)
                for _ in 0..<100 {
                    if !first.sleeping && !first.waking { break }
                    try await Task.sleep(nanoseconds:100_000_000)
                }
                guard let web=first.testBridge?.webView,first.error==nil,first.isDirty,
                      try await web.evaluateJavaScript("window.__mdEditorBridge.getEditor().state.doc.textContent.includes('Sleep edit')") as? Bool == true,
                      try await web.evaluateJavaScript("window.__mdEditorBridge.getEditor().commands.undo()") as? Bool == true,
                      try await web.evaluateJavaScript("!window.__mdEditorBridge.getEditor().state.doc.textContent.includes('Sleep edit')") as? Bool == true
                    else { throw Failure("wake/undo: \(String(describing:first.error))") }
                try measure("wake")
                manager.cleanSessions()
                guard docs.allSatisfy({ !FileManager.default.fileExists(atPath:TabCache.file($0.documentID).path) })
                    else { throw Failure("session cache cleanup") }
                Recovery.remove(first.documentID)
                Recovery.queue.sync {}
                print("PASS: disk sleep, dirty wake and Undo")
                exit(0)
            } catch { print("FAIL:",error);exit(1) }
        }
        app.run()
    }
    struct Failure: Error { let message:String; init(_ message:String){self.message=message} }
}
