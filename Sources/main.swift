import AppKit
import WebKit
import UniformTypeIdentifiers

let appName = "Disk Map"
let wholeMacRoot = "/System/Volumes/Data"
let supportDir = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Application Support/Disk Map", isDirectory: true)
let historyURL = supportDir.appendingPathComponent("history.json")
let projectURL = Bundle.main.object(forInfoDictionaryKey: "DMProjectURL") as? String ?? ""

/// Transparent strip over the page's top bar: drags the window, and double-click
/// does what the user chose in System Settings (zoom or minimize).
final class TitlebarDragView: NSView {
    static let height: CGFloat = 38   // matches .titlebar in app.html
    override var mouseDownCanMoveWindow: Bool { true }
    override func mouseDown(with event: NSEvent) {
        guard let w = window else { return }
        if event.clickCount == 2 {
            switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
            case "Minimize": w.miniaturize(nil)
            case "None": break
            default: w.zoom(nil)
            }
        } else {
            w.performDrag(with: event)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, WKScriptMessageHandler, WKNavigationDelegate, NSWindowDelegate {
    var window: NSWindow!
    var web: WKWebView!
    var scanner: Scanner?
    var lastResultJSON: String?
    var lastRoot = wholeMacRoot

    func applicationDidFinishLaunching(_ note: Notification) {
        buildMenu()
        let config = WKWebViewConfiguration()
        config.userContentController.add(self, name: "dm")
        web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        web.setValue(false, forKey: "drawsBackground")
        if #available(macOS 13.3, *) { web.isInspectable = true }

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1320, height: 860),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.title = appName
        // The page draws its own "Disk Map" title in its 38px top bar, so hide the native one.
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width: 900, height: 600)
        // The web view fills the whole window (including under the title bar) and swallows
        // mouse-downs, so put a native strip over the page's top bar to move the window.
        let container = NSView()
        web.autoresizingMask = [.width, .height]
        container.addSubview(web)
        let drag = TitlebarDragView(frame: NSRect(x: 0, y: 0, width: 1320, height: TitlebarDragView.height))
        drag.autoresizingMask = [.width, .minYMargin]
        container.addSubview(drag)
        window.contentView = container
        web.frame = container.bounds
        drag.frame = NSRect(x: 0, y: container.bounds.height - TitlebarDragView.height,
                            width: container.bounds.width, height: TitlebarDragView.height)
        window.delegate = self
        window.setFrameAutosaveName("MainWindow")
        if !window.setFrameUsingName("MainWindow") { window.center() }
        window.makeKeyAndOrderFront(nil)

        let res = Bundle.main.resourceURL!
        web.loadFileURL(res.appendingPathComponent("app.html"), allowingReadAccessTo: res)
        NSApp.activate(ignoringOtherApps: true)
        // Re-check access whenever the user comes back from System Settings.
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self = self else { return }
            self.js("fdaStatus", ["fda": self.fdaJSON()])
        }
    }

    /// Full Disk Access can't be requested with a system prompt; the user grants it in
    /// System Settings › Privacy & Security › Full Disk Access. We detect it by listing a
    /// folder macOS only shows to apps with that permission. Returns nil if unknown.
    func fullDiskAccess() -> Bool? {
        let home = NSHomeDirectory()
        for p in ["\(home)/Library/Safari", "\(home)/Library/Containers/com.apple.stocks", "\(home)/Library/Mail"] {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: p, isDirectory: &isDir), isDir.boolValue else { continue }
            return (try? FileManager.default.contentsOfDirectory(atPath: p)) != nil
        }
        return nil
    }

    /// JSON-safe value: true, false or null (unknown).
    func fdaJSON() -> Any { fullDiskAccess().map { $0 as Any } ?? NSNull() }

    @objc func relaunch() {
        let path = Bundle.main.bundlePath
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", path]
        try? p.run()
        NSApp.terminate(nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }

    // MARK: menu
    func buildMenu() {
        let main = NSMenu()
        func item(_ t: String, _ a: Selector?, _ k: String = "", _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let i = NSMenuItem(title: t, action: a, keyEquivalent: k); i.keyEquivalentModifierMask = mods; return i
        }
        let appMenu = NSMenu()
        appMenu.addItem(item("About \(appName)", #selector(NSApplication.orderFrontStandardAboutPanel(_:))))
        appMenu.addItem(.separator())
        appMenu.addItem(item("Open Full Disk Access Settings…", #selector(openFDA)))
        appMenu.addItem(.separator())
        appMenu.addItem(item("Hide \(appName)", #selector(NSApplication.hide(_:)), "h"))
        appMenu.addItem(item("Quit \(appName)", #selector(NSApplication.terminate(_:)), "q"))
        let file = NSMenu(title: "File")
        file.addItem(item("Scan Whole Mac", #selector(menuScanMac), "n"))
        file.addItem(item("Scan Folder…", #selector(menuScanFolder), "o"))
        file.addItem(item("Rescan", #selector(menuRescan), "r"))
        file.addItem(.separator())
        file.addItem(item("Export Report as HTML…", #selector(exportReport), "e"))
        file.addItem(.separator())
        file.addItem(item("Close Window", #selector(NSWindow.performClose(_:)), "w"))
        let edit = NSMenu(title: "Edit")
        edit.addItem(item("Copy", #selector(NSText.copy(_:)), "c"))
        edit.addItem(item("Select All", #selector(NSText.selectAll(_:)), "a"))
        let win = NSMenu(title: "Window")
        win.addItem(item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"))
        win.addItem(item("Zoom", #selector(NSWindow.performZoom(_:))))
        let help = NSMenu(title: "Help")
        if !projectURL.isEmpty { help.addItem(item("\(appName) Website", #selector(openWebsite))) }
        for (title, m) in [("", appMenu), ("File", file), ("Edit", edit), ("Window", win), ("Help", help)] {
            let top = NSMenuItem(title: title, action: nil, keyEquivalent: ""); top.submenu = m; main.addItem(top)
        }
        NSApp.mainMenu = main
        NSApp.windowsMenu = win
        NSApp.helpMenu = help
    }

    @objc func menuScanMac() { startScan(wholeMacRoot) }
    @objc func menuScanFolder() { chooseFolder() }
    @objc func menuRescan() { startScan(lastRoot) }
    @objc func openWebsite() { if let u = URL(string: projectURL) { NSWorkspace.shared.open(u) } }
    @objc func openFDA() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
    }

    // MARK: JS bridge
    func js(_ fn: String, _ payload: Any) {
        guard let d = try? JSONSerialization.data(withJSONObject: payload, options: [.fragmentsAllowed]),
              let s = String(data: d, encoding: .utf8) else { return }
        web.evaluateJavaScript("DM.\(fn)(\(s))", completionHandler: nil)
    }

    func userContentController(_ uc: WKUserContentController, didReceive msg: WKScriptMessage) {
        guard let body = msg.body as? [String: Any], let cmd = body["cmd"] as? String else { return }
        let path = body["path"] as? String ?? ""
        switch cmd {
        case "ready": sendInit()
        case "scanMac": startScan(wholeMacRoot, minMB: body["minMB"] as? Double ?? 10)
        case "scanFolder": chooseFolder(minMB: body["minMB"] as? Double ?? 10)
        case "rescan": startScan(lastRoot, minMB: body["minMB"] as? Double ?? 10)
        case "cancel": scanner?.cancel()
        case "reveal": reveal(path, open: false)
        case "open": reveal(path, open: true)
        case "copy":
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(realPath(path), forType: .string)
        case "export": exportReport()
        case "saveHistory":
            if let h = body["history"] {
                try? FileManager.default.createDirectory(at: supportDir, withIntermediateDirectories: true)
                if let d = try? JSONSerialization.data(withJSONObject: h) { try? d.write(to: historyURL) }
            }
        case "openFDA": openFDA()
        case "revealApp": NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
        case "relaunch": relaunch()
        case "openURL": if let u = URL(string: body["url"] as? String ?? ""), u.scheme == "https" { NSWorkspace.shared.open(u) }
        default: break
        }
    }

    func sendInit() {
        var history: Any = []
        if let d = try? Data(contentsOf: historyURL), let h = try? JSONSerialization.jsonObject(with: d) { history = h }
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        js("init", ["history": history, "home": NSHomeDirectory(), "user": NSUserName(),
                    "fda": fdaJSON(), "version": v, "website": projectURL, "disk": diskDict()])
    }

    func diskDict() -> [String: Any] {
        let s = DiskStats.current()
        return ["name": s.name, "cap": s.capacity, "free": s.free]
    }


    /// Paths in the report are shown without the /System/Volumes/Data prefix.
    func realPath(_ p: String) -> String {
        if FileManager.default.fileExists(atPath: p) { return p }
        let alt = wholeMacRoot + p
        return FileManager.default.fileExists(atPath: alt) ? alt : p
    }

    func reveal(_ p: String, open: Bool) {
        var path = realPath(p)
        var isDir: ObjCBool = false
        while !FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && path.count > 1 {
            path = (path as NSString).deletingLastPathComponent  // folder was removed since the scan
        }
        let url = URL(fileURLWithPath: path)
        if open && isDir.boolValue { NSWorkspace.shared.open(url) }
        else { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    // MARK: scanning
    func chooseFolder(minMB: Double = 10) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Scan"
        panel.message = "Choose a folder or drive to scan"
        panel.beginSheetModal(for: window) { r in
            if r == .OK, let u = panel.url { self.startScan(u.path, minMB: minMB) }
        }
    }

    func startScan(_ root: String, minMB: Double = 10) {
        scanner?.cancel()
        let s = Scanner()
        scanner = s
        lastRoot = root
        js("scanStarted", ["root": root, "whole": root == wholeMacRoot])
        let minBytes = Int64(max(1, minMB) * 1_048_576)
        DispatchQueue.global(qos: .userInitiated).async {
            let result = s.scan(root: root, minBytes: minBytes) { p in
                DispatchQueue.main.async {
                    guard self.scanner === s else { return }
                    self.js("progress", ["folders": p.folders, "files": p.files, "bytes": p.bytes, "current": p.current])
                }
            }
            DispatchQueue.main.async {
                guard self.scanner === s else { return }
                self.scanner = nil
                guard let r = result else { self.js("cancelled", [:]); return }
                let payload: [String: Any] = [
                    "root": r.root, "whole": r.root == wholeMacRoot,
                    "entries": r.entries.map { [$0.0, $0.1] },
                    "folders": r.folders, "files": r.files, "unreadable": r.unreadable, "seconds": r.seconds,
                    "disk": self.diskDict(), "fda": self.fdaJSON(), "unreadableAny": r.unreadable > 0,
                    "user": NSUserName(), "home": NSHomeDirectory(),
                    "scanned": ISO8601DateFormatter().string(from: Date()), "minMB": minMB,
                ]
                guard let d = try? JSONSerialization.data(withJSONObject: payload),
                      let json = String(data: d, encoding: .utf8) else { return }
                self.lastResultJSON = json
                self.web.evaluateJavaScript("DM.result(\(json))", completionHandler: nil)
            }
        }
    }

    // MARK: export
    @objc func exportReport() {
        guard let json = lastResultJSON,
              let tpl = try? String(contentsOf: Bundle.main.resourceURL!.appendingPathComponent("app.html"), encoding: .utf8)
        else { NSSound.beep(); return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.html]
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        panel.nameFieldStringValue = "Disk Map \(f.string(from: Date())).html"
        panel.beginSheetModal(for: window) { r in
            guard r == .OK, let url = panel.url else { return }
            let safe = json.replacingOccurrences(of: "</", with: "<\\/")
            let html = tpl.replacingOccurrences(of: "<!--EMBED-->", with: "<script>window.__EMBED__=\(safe);</script>")
            try? html.write(to: url, atomically: true, encoding: .utf8)
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let u = a.request.url, u.scheme == "https" { NSWorkspace.shared.open(u); decisionHandler(.cancel); return }
        decisionHandler(.allow)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
