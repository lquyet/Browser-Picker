import AppKit
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let picker = PickerController()
    private var statusItem: NSStatusItem?
    private let menu = NSMenu()
    private var receivedURL = false

    private static let gurl: UInt32 = 0x4755_524C // 'GURL'
    private static let senderPIDAttr: UInt32 = 0x7370_6964 // 'spid'

    // MARK: Lifecycle

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Register before launch finishes so the URL that cold-launched us is not missed.
        NSAppleEventManager.shared().setEventHandler(
            self, andSelector: #selector(handleGetURL(_:withReply:)),
            forEventClass: Self.gurl, andEventID: Self.gurl)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        ConfigStore.ensureExists()
        buildMenu()
        refreshStatusItem()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [self] in
            if !receivedURL && !isDefaultBrowser { promptSetDefault() }
        }
    }

    /// Double-clicking the app while it runs shows the menu (handy when the menu bar icon is hidden).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        NSApp.activate(ignoringOtherApps: true)
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        return false
    }

    // MARK: URL handling

    @objc private func handleGetURL(_ event: NSAppleEventDescriptor, withReply reply: NSAppleEventDescriptor) {
        guard let string = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue,
              let url = URL(string: string) else { return }
        receivedURL = true

        // Which app asked to open the link? Prefer the Apple event's sender, else the frontmost app.
        var source: NSRunningApplication?
        if let pid = event.attributeDescriptor(forKeyword: Self.senderPIDAttr)?.int32Value, pid > 0,
           pid != ProcessInfo.processInfo.processIdentifier {
            source = NSRunningApplication(processIdentifier: pid)
        }
        if source?.bundleIdentifier == nil {
            let front = NSWorkspace.shared.frontmostApplication
            if front?.processIdentifier != ProcessInfo.processInfo.processIdentifier { source = front }
        }
        route(url, source: source)
    }

    private func route(_ url: URL, source: NSRunningApplication?) {
        let config = ConfigStore.load()
        let all = Browsers.discover()
        let hidden = Set(config.hidden)
        let visible = all.filter { !hidden.contains($0.id) && !hidden.contains($0.bundleID) }

        // Holding ⌥ while clicking a link always shows the picker, ignoring rules.
        if !NSEvent.modifierFlags.contains(.option),
           let rule = config.rules.first(where: { $0.matches(url: url, sourceApp: source?.bundleIdentifier) }),
           let target = all.first(where: { $0.id == rule.target })
                ?? all.first(where: { $0.bundleID == rule.target && $0.profileDir == nil }) {
            Browsers.open(url, in: target)
            return
        }

        if visible.count == 1 {
            Browsers.open(url, in: visible[0])
            return
        }
        guard !visible.isEmpty else {
            alert("No browsers found", "Browser Picker couldn't find any other browser to open \(url.absoluteString).")
            return
        }

        let model = PickerModel(url: url,
                                sourceName: source?.localizedName,
                                sourceBundleID: source?.bundleIdentifier,
                                targets: visible)
        model.onPick = { [weak self] target, remember in
            self?.picker.close()
            self?.remember(remember, url: url, source: source?.bundleIdentifier, target: target)
            Browsers.open(url, in: target)
        }
        picker.show(model)
    }

    private func remember(_ scope: RememberScope, url: URL, source: String?, target: Target) {
        let rule: Rule
        switch scope {
        case .never: return
        case .host:
            guard let host = url.host else { return }
            rule = Rule(host: host, target: target.id)
        case .source:
            guard let source else { return }
            rule = Rule(sourceApp: source, target: target.id)
        }
        var config = ConfigStore.load()
        config.rules.append(rule)
        ConfigStore.save(config)
    }

    // MARK: Default browser

    private var isDefaultBrowser: Bool {
        guard let handler = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!) else {
            return false
        }
        return Bundle(url: handler)?.bundleIdentifier == Bundle.main.bundleIdentifier
    }

    private func promptSetDefault() {
        let a = NSAlert()
        a.messageText = "Make Browser Picker your default browser?"
        a.informativeText = "Links opened from other apps will then show a picker so you can choose the browser and profile (Google account)."
        a.addButton(withTitle: "Set as Default")
        a.addButton(withTitle: "Not Now")
        NSApp.activate(ignoringOtherApps: true)
        if a.runModal() == .alertFirstButtonReturn { setAsDefault() }
    }

    @objc private func setAsDefault() {
        let me = Bundle.main.bundleURL
        // macOS shows its own confirmation dialog for this.
        NSWorkspace.shared.setDefaultApplication(at: me, toOpenURLsWithScheme: "http") { error in
            if let error { NSLog("BrowserPicker: set default http failed: \(error)") }
            NSWorkspace.shared.setDefaultApplication(at: me, toOpenURLsWithScheme: "https") { error in
                if let error { NSLog("BrowserPicker: set default https failed: \(error)") }
            }
        }
    }

    // MARK: Menu

    private func buildMenu() {
        menu.delegate = self
        menu.addItem(withTitle: "Browser Picker", action: nil, keyEquivalent: "").isEnabled = false
        menu.addItem(.separator())
        menu.addItem(withTitle: "Set as Default Browser", action: #selector(setAsDefault), keyEquivalent: "").tag = 1
        menu.addItem(withTitle: "Test Picker", action: #selector(testPicker), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Edit Rules…", action: #selector(editConfig), keyEquivalent: "")
        menu.addItem(withTitle: "Copy Target IDs", action: #selector(copyTargetIDs), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Browser Picker", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        for item in menu.items where item.action != #selector(NSApplication.terminate(_:)) { item.target = self }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        if let item = menu.item(withTag: 1) {
            let isDefault = isDefaultBrowser
            item.title = isDefault ? "Default Browser" : "Set as Default Browser"
            item.state = isDefault ? .on : .off
        }
        refreshStatusItem()
    }

    private func refreshStatusItem() {
        if ConfigStore.load().hideMenuBarIcon {
            if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
            statusItem = nil
        } else if statusItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.image = NSImage(systemSymbolName: "arrow.triangle.branch",
                                         accessibilityDescription: "Browser Picker")
            item.menu = menu
            statusItem = item
        }
    }

    @objc private func testPicker() {
        route(URL(string: "https://accounts.google.com/")!, source: nil)
    }

    @objc private func editConfig() {
        ConfigStore.ensureExists()
        let editor = NSWorkspace.shared.urlForApplication(toOpen: .plainText)
            ?? URL(fileURLWithPath: "/System/Applications/TextEdit.app")
        NSWorkspace.shared.open([ConfigStore.fileURL], withApplicationAt: editor,
                                configuration: NSWorkspace.OpenConfiguration())
    }

    @objc private func copyTargetIDs() {
        let text = Browsers.discover()
            .map { t in "\(t.id)\t\(t.title)" + (t.email.map { " <\($0)>" } ?? "") }
            .joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }
}
