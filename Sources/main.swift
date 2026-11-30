import AppKit

// `BrowserPicker --list` prints the detected browsers/profiles and exits (useful for writing rules).
if CommandLine.arguments.contains("--list") {
    for t in Browsers.discover() {
        print("\(t.id)\t\(t.title)" + (t.email.map { " <\($0)>" } ?? ""))
    }
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
