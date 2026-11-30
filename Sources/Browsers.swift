import AppKit
import UniformTypeIdentifiers

/// One thing a link can be opened in: a browser, or a specific profile of a Chromium browser.
struct Target: Identifiable {
    /// "com.google.Chrome" or "com.google.Chrome#Profile 1" — used in config rules.
    let id: String
    let appURL: URL
    let bundleID: String
    let appName: String
    let profileDir: String?
    let profileName: String?
    let email: String?
    let avatar: NSImage?
    let appIcon: NSImage

    var title: String { profileName ?? appName }
    var subtitle: String? {
        guard profileDir != nil else { return nil }
        return [appName, email].compactMap { $0 }.joined(separator: " · ")
    }
}

enum Browsers {
    /// Chromium-family browsers whose profiles we can enumerate (relative to ~/Library/Application Support).
    static let chromiumDataDirs: [String: String] = [
        "com.google.Chrome": "Google/Chrome",
        "com.google.Chrome.beta": "Google/Chrome Beta",
        "com.google.Chrome.dev": "Google/Chrome Dev",
        "com.google.Chrome.canary": "Google/Chrome Canary",
        "org.chromium.Chromium": "Chromium",
        "com.brave.Browser": "BraveSoftware/Brave-Browser",
        "com.brave.Browser.beta": "BraveSoftware/Brave-Browser-Beta",
        "com.brave.Browser.nightly": "BraveSoftware/Brave-Browser-Nightly",
        "com.microsoft.edgemac": "Microsoft Edge",
        "com.microsoft.edgemac.Beta": "Microsoft Edge Beta",
        "com.microsoft.edgemac.Dev": "Microsoft Edge Dev",
        "com.vivaldi.Vivaldi": "Vivaldi",
    ]

    /// All browsers + profiles installed on this Mac (excluding ourselves).
    static func discover() -> [Target] {
        let selfID = Bundle.main.bundleIdentifier
        // Real browsers handle both https links and HTML files; this drops apps that merely
        // claim https for deep links (chat apps, editors, ...).
        let htmlApps = Set(NSWorkspace.shared.urlsForApplications(toOpen: .html)
            .compactMap { Bundle(url: $0)?.bundleIdentifier })
        var bundleIDs: [String] = []
        for url in NSWorkspace.shared.urlsForApplications(toOpen: URL(string: "https://example.com")!) {
            guard let bid = Bundle(url: url)?.bundleIdentifier, bid != selfID, htmlApps.contains(bid),
                  !bundleIDs.contains(bid) else { continue }
            bundleIDs.append(bid)
        }

        var result: [Target] = []
        for bid in bundleIDs {
            guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) else { continue }
            var name = FileManager.default.displayName(atPath: appURL.path)
            if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
            let icon = NSWorkspace.shared.icon(forFile: appURL.path)

            let profiles = chromiumProfiles(bundleID: bid)
            if profiles.count > 1 {
                for p in profiles {
                    result.append(Target(id: "\(bid)#\(p.dir)", appURL: appURL, bundleID: bid, appName: name,
                                         profileDir: p.dir, profileName: p.name, email: p.email,
                                         avatar: p.avatar, appIcon: icon))
                }
            } else {
                result.append(Target(id: bid, appURL: appURL, bundleID: bid, appName: name,
                                     profileDir: nil, profileName: nil, email: nil, avatar: nil, appIcon: icon))
            }
        }
        // Group by app name; profiles keep the browser's own order.
        return result.enumerated()
            .sorted { a, b in
                let c = a.element.appName.localizedCaseInsensitiveCompare(b.element.appName)
                return c == .orderedSame ? a.offset < b.offset : c == .orderedAscending
            }
            .map(\.element)
    }

    struct Profile { let dir: String; let name: String; let email: String?; let avatar: NSImage? }

    static func chromiumProfiles(bundleID: String) -> [Profile] {
        guard let rel = chromiumDataDirs[bundleID] else { return [] }
        let base = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support")
            .appendingPathComponent(rel)
        guard let data = try? Data(contentsOf: base.appendingPathComponent("Local State")),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let profile = json["profile"] as? [String: Any],
              let cache = profile["info_cache"] as? [String: [String: Any]]
        else { return [] }

        var order = (profile["profiles_order"] as? [String] ?? []).filter { cache[$0] != nil }
        order += cache.keys.filter { !order.contains($0) }.sorted()

        return order.map { dir in
            let info = cache[dir] ?? [:]
            let email = (info["user_name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            let profDir = base.appendingPathComponent(dir)
            let avatar = ["Google Profile Picture.png", "Edge Profile Picture.png"]
                .lazy.compactMap { NSImage(contentsOf: profDir.appendingPathComponent($0)) }.first
            return Profile(dir: dir, name: info["name"] as? String ?? dir, email: email, avatar: avatar)
        }
    }

    static func open(_ url: URL, in target: Target) {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true

        guard let profileDir = target.profileDir else {
            NSWorkspace.shared.open([url], withApplicationAt: target.appURL, configuration: config)
            return
        }

        // Equivalent of `open -na "Google Chrome" --args --profile-directory=X URL`:
        // a new process starts, hands the URL to the running instance's profile, and exits.
        config.createsNewApplicationInstance = true
        config.arguments = ["--profile-directory=\(profileDir)", url.absoluteString]
        NSWorkspace.shared.openApplication(at: target.appURL, configuration: config) { _, error in
            if let error { NSLog("BrowserPicker: failed to open \(target.id): \(error)") }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                NSRunningApplication.runningApplications(withBundleIdentifier: target.bundleID)
                    .first { !$0.isTerminated }?
                    .activate(options: [])
            }
        }
    }
}
