import Foundation

/// A routing rule. Every condition that is set must match; the first matching rule wins.
struct Rule: Codable, Equatable {
    /// Glob on the URL host, e.g. "*.atlassian.net" or "github.com".
    var host: String?
    /// Regular expression on the full URL.
    var urlRegex: String?
    /// Bundle ID of the app that opened the link, e.g. "com.tinyspeck.slackmacgap".
    var sourceApp: String?
    /// Target ID, e.g. "com.google.Chrome#Profile 1" or "com.apple.Safari".
    var target: String

    func matches(url: URL, sourceApp source: String?) -> Bool {
        if host == nil && urlRegex == nil && sourceApp == nil { return false }
        if let host {
            guard let urlHost = url.host,
                  NSPredicate(format: "SELF LIKE[c] %@", host).evaluate(with: urlHost) else { return false }
        }
        if let urlRegex {
            guard url.absoluteString.range(of: urlRegex, options: .regularExpression) != nil else { return false }
        }
        if let sourceApp {
            guard let source, sourceApp.caseInsensitiveCompare(source) == .orderedSame else { return false }
        }
        return true
    }
}

struct Config: Codable {
    var rules: [Rule] = []
    /// Target IDs (or bare bundle IDs) to leave out of the picker.
    var hidden: [String] = []
    var hideMenuBarIcon: Bool = false

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rules = try c.decodeIfPresent([Rule].self, forKey: .rules) ?? []
        hidden = try c.decodeIfPresent([String].self, forKey: .hidden) ?? []
        hideMenuBarIcon = try c.decodeIfPresent(Bool.self, forKey: .hideMenuBarIcon) ?? false
    }
}

enum ConfigStore {
    static let fileURL: URL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/BrowserPicker/config.json")

    static func ensureExists() {
        guard !FileManager.default.fileExists(atPath: fileURL.path) else { return }
        save(Config())
    }

    static func load() -> Config {
        guard let data = try? Data(contentsOf: fileURL) else { return Config() }
        do {
            return try JSONDecoder().decode(Config.self, from: data)
        } catch {
            NSLog("BrowserPicker: invalid config.json: \(error)")
            return Config()
        }
    }

    static func save(_ config: Config) {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try enc.encode(config).write(to: fileURL, options: .atomic)
        } catch {
            NSLog("BrowserPicker: failed to save config: \(error)")
        }
    }
}
