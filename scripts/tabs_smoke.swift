import AppKit
import WebKit

@main
struct TabsSmoke {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
                defer { try? FileManager.default.removeItem(at: root) }
                let a = root.appendingPathComponent("Typography.md")
                let b = root.appendingPathComponent("Tokens.md")
                let alias = root.appendingPathComponent("Link.md")
                try "# Design System\n\n## Typography\n\n### Type Scale\n\n| Role | Size | Token |\n| --- | --- | --- |\n| caption | 10px | `--text-caption` |".write(to:a,atomically:true,encoding:.utf8)
                try "# Design Tokens".write(to:b,atomically:true,encoding:.utf8)
                try FileManager.default.createSymbolicLink(at:alias,withDestinationURL:a)
                let manager = WindowManager.shared
                manager.open(urls:[a,b,alias],useActiveEmptyWindow:true)
                try await Task.sleep(nanoseconds:2_000_000_000)
                guard let first=manager.windowForFile(a), let second=manager.windowForFile(b),
                      first !== second, first.tabbedWindows?.count == 2,
                      manager.windowForFile(alias) === first else { print("FAIL: tab grouping");exit(1) }
                manager.open(urls:[a],useActiveEmptyWindow:true)
                guard first.tabGroup?.selectedWindow === first else { print("FAIL: focus");exit(1) }
                try await Task.sleep(nanoseconds:500_000_000)
                guard let store=manager.storeForTest(first),let view=store.testBridge?.webView else {exit(1)}
                store.menuAction("readOnly")
                try await Task.sleep(nanoseconds:200_000_000)
                guard store.readOnly, try await view.evaluateJavaScript("""
                  (() => {
                    if(window.__mdEditorBridge.getEditor().isEditable)return false;
                    document.querySelector('[data-view=source]').click();
                    const locked=!document.querySelector('#source-editor .ProseMirror').isContentEditable;
                    document.querySelector('[data-view=preview]').click();
                    document.querySelector('#readonly-pill').click();
                    return locked && window.__mdEditorBridge.getEditor().isEditable;
                  })()
                  """) as? Bool == true else {print("FAIL: read-only");exit(1)}
                store.menuAction("find")
                try await Task.sleep(nanoseconds:200_000_000)
                guard !store.readOnly, !store.isDirty, try await view.evaluateJavaScript("""
                  (() => {
                    const bar=document.querySelector('.find-bar-input');
                    if(!bar?.getClientRects().length)return false;
                    document.querySelector('.find-bar-close').click();
                    return true;
                  })()
                  """) as? Bool == true else {print("FAIL: Find or unlock");exit(1)}
                let gaps=try await view.evaluateJavaScript("""
                  (() => {
                    const button=document.querySelector('#outline-btn'), panel=document.querySelector('#outline-panel');
                    if(!button.dataset.tip.startsWith('Page Content')||document.querySelector('#actions-btn'))return [];
                    if(panel.classList.contains('hidden'))button.click();
                    if(panel.querySelector('.outline-rail,.outline-active-marker'))return [];
                    const gap=()=>document.querySelector('#editor h1').getBoundingClientRect().left-panel.getBoundingClientRect().right;
                    const first=gap();
                    document.querySelector('#fullwidth-btn').click();
                    const second=gap();
                    document.querySelector('#fullwidth-btn').click();
                    return [first,second];
                  })()
                  """)
                print("Page Content gaps:",gaps as? [Int] ?? [])
                guard gaps as? [Int] == [4,4] else {exit(1)}
                try await Task.sleep(nanoseconds:300_000_000)
                if let content=first.contentView, let rep=content.bitmapImageRepForCachingDisplay(in:content.bounds) {
                    content.cacheDisplay(in:content.bounds,to:rep)
                    try rep.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:".build/tabs-smoke.png"))
                }
                first.moveTabToNewWindow(nil)
                try await Task.sleep(nanoseconds:500_000_000)
                guard (first.tabbedWindows?.count ?? 1)==1, manager.windowForFile(a)===first else { print("FAIL: detach");exit(1) }
                print("PASS: duplicate, symlink, tabs, focus and detach")
                exit(0)
            } catch { print(error); exit(1) }
        }
        app.run()
    }
}
