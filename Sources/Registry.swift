import Foundation

/// The switch belongs to the hosting application. An app may register several status items.
struct AppRule: Equatable, Sendable {
    let key: String
    let bundle: String
    let sources: [String]
    let allowed: Bool
    let path: URL?

    var canEdit: Bool {
        !bundle.isEmpty && !Self.protected(bundle) && !sources.contains(where: { $0.lowercased() == "local.shouyishou.menufold" })
    }

    static func isManager(_ id: String) -> Bool {
        let name = id.lowercased()
        return name == "local.shouyishou.menufold" || name.hasPrefix("local.shouyishou.menufold.")
    }
    static func protected(_ id: String) -> Bool {
        isManager(id) || id.lowercased().hasPrefix("com.apple.")
    }
}

enum RuleProblem: LocalizedError {
    case unavailable, format, changed, protectedItem, failed, systemChanged
    var errorDescription: String? {
        switch self {
        case .unavailable: return "读不到菜单栏设置。请在系统设置中检查「允许在菜单栏显示」。"
        case .format: return "系统的菜单栏记录格式已变化。为保护现有设置，已停止写入。"
        case .changed: return "这个开关已在其他地方更改，请刷新后再试。"
        case .protectedItem: return "这个项目由系统管理，请前往菜单栏设置。"
        case .failed: return "系统没有保存这个选择。请前往菜单栏设置核对。"
        case .systemChanged: return "菜单栏刚刚发生了其他更改，已重新读取系统设置。"
        }
    }
}

/// Decode the preferences conservatively. Preserve unknown locations, fields and pair order.
/// This is an implementation detail of Tahoe. Never create a missing application record.
struct Registry {
    private var payload: [[String: Any]]
    private var offsets: [String: Int] = [:]
    private(set) var rules: [String: AppRule] = [:]

    static func bundle(_ node: [String: Any]) -> String? {
        (node["bundle"] as? [String: Any])?["_0"] as? String
    }

    init(data: Data) throws {
        guard data.count < 8_388_608,
              let array = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [[String: Any]],
              array.count.isMultiple(of: 2) else { throw RuleProblem.format }
        payload = array
        for i in stride(from: 0, to: array.count, by: 2) {
            let key = array[i], value = array[i + 1]
            guard let location = value["location"] as? [String: Any],
                  location as NSDictionary == key as NSDictionary,
                  let bit = value["isAllowed"] as? NSNumber,
                  CFGetTypeID(bit) == CFBooleanGetTypeID(),
                  let sources = value["menuItemLocations"] as? [[String: Any]] else { throw RuleProblem.format }
            var id: String
            var token: String
            var appURL: URL?
            if let bundle = Self.bundle(key), !bundle.isEmpty {
                id = bundle
                token = bundle.lowercased()
            } else if let path = ((key["adhocBinary"] as? [String: Any])?["_0"] as? [String: Any])?["relative"] as? String,
                      let url = URL(string: path), url.isFileURL,
                      let part = url.path.range(of: ".app/Contents/MacOS/", options: .backwards) {
                let app = URL(fileURLWithPath: String(url.path[..<part.lowerBound]) + ".app")
                guard let bundle = Bundle(url: app)?.bundleIdentifier else { continue }
                id = bundle
                token = "binary:" + path
                appURL = app
            } else {
                continue  // Command-line tools without an application bundle have no app switch here.
            }
            guard offsets[token] == nil else { throw RuleProblem.format }
            offsets[token] = i + 1
            rules[token] = AppRule(key: token, bundle: id,
                                    sources: sources.compactMap(Self.bundle).sorted(),
                                    allowed: bit.boolValue, path: appURL)
        }
    }

    /// Exact bundle entries take precedence over historical helper associations.
    func owner(of bundle: String) -> AppRule? {
        if let direct = rules[bundle.lowercased()] { return direct }
        let matches = rules.values.filter {
            $0.bundle.caseInsensitiveCompare(bundle) == .orderedSame ||
            $0.sources.contains(where: { $0.caseInsensitiveCompare(bundle) == .orderedSame })
        }
        return matches.count == 1 ? matches.first : nil
    }

    func encoding(changes: [String: Bool]) throws -> Data {
        var next = payload
        for (token, flag) in changes {
            guard let offset = offsets[token], let rule = rules[token], rule.canEdit else {
                throw RuleProblem.protectedItem
            }
            next[offset]["isAllowed"] = flag
        }
        return try PropertyListSerialization.data(fromPropertyList: next, format: .binary, options: 0)
    }
}

enum SystemRules {
    static let domain = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Group Containers/group.com.apple.controlcenter/Library/Preferences/group.com.apple.controlcenter").path as CFString
    static let key = "trackedApplications" as CFString

    static func data() throws -> Data {
        guard CFPreferencesAppSynchronize(domain),
              let data = CFPreferencesCopyAppValue(key, domain) as? Data else { throw RuleProblem.unavailable }
        return data
    }

    /// Main-thread callers serialize requests. Merge each click into the latest value, then verify by
    /// identity. The system can reorder the serialized pairs when it acknowledges the change.
    static func apply(_ expected: [AppRule], allow: Bool) throws -> Registry {
        guard ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 26 else { throw RuleProblem.format }
        guard !expected.isEmpty else { throw RuleProblem.changed }
        for _ in 0..<3 {
            let before = try data()
            let current = try Registry(data: before)
            var edits = [String: Bool]()
            for rule in expected {
                guard current.rules[rule.key] == rule, rule.allowed != allow else { throw RuleProblem.changed }
                edits[rule.key] = allow
            }
            let output = try current.encoding(changes: edits)
            guard try data() == before else { continue }
            CFPreferencesSetAppValue(key, output as CFData, domain)
            guard CFPreferencesAppSynchronize(domain) else { throw RuleProblem.failed }
            let saved = try Registry(data: data())
            for (id, desired) in edits where saved.rules[id]?.allowed != desired { throw RuleProblem.failed }
            for (id, rule) in current.rules where edits[id] == nil {
                if let other = saved.rules[id], other.allowed != rule.allowed { throw RuleProblem.systemChanged }
            }
            return saved
        }
        throw RuleProblem.changed
    }
}
