import AppKit
import ApplicationServices
import ScreenCaptureKit

struct RunningApp: Hashable, Sendable {
    let id: String
    let name: String
    let url: URL
    let pid: pid_t
    let birth: Int64
    var token: String { "\(id):\(pid):\(birth)" }

    @MainActor static func current(_ registry: Registry?) -> [RunningApp] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard !app.isTerminated, app.isFinishedLaunching,
                  let id = app.bundleIdentifier, let url = app.bundleURL,
                  !AppRule.protected(id), app.activationPolicy != .prohibited || registry?.owner(of: id) != nil,
                  app.processIdentifier != getpid() else { return nil }
            return RunningApp(id: id, name: app.localizedName ?? url.deletingPathExtension().lastPathComponent,
                              url: url, pid: app.processIdentifier,
                              birth: Int64((app.launchDate?.timeIntervalSince1970 ?? 0) * 1000))
        }
    }
}

struct MenuWindow: Equatable, Sendable {
    let number: CGWindowID
    let frame: CGRect
    let visible: Bool
}

struct MenuWindows: Equatable, Sendable {
    let controlCenter: String
    let items: [MenuWindow]

    static func read() -> MenuWindows {
        let empty = MenuWindows(controlCenter: "", items: [])
        guard let owner = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.controlcenter").first,
              let records = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return empty }
        let session = "\(owner.processIdentifier)-\(Int(owner.launchDate?.timeIntervalSince1970 ?? 0))"
        let items: [MenuWindow] = records.compactMap { record in
            guard record[kCGWindowOwnerPID as String] as? Int32 == owner.processIdentifier,
                  record[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.statusWindow)),
                  let n = record[kCGWindowNumber as String] as? CGWindowID,
                  let f = record[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = f["X"], let y = f["Y"], let w = f["Width"], let h = f["Height"],
                  (6...350).contains(w), (16...48).contains(h) else { return nil }
            return MenuWindow(number: n, frame: .init(x: x, y: y, width: w, height: h),
                              visible: record[kCGWindowIsOnscreen as String] as? Bool ?? false)
        }
        return MenuWindows(controlCenter: session, items: items.sorted { $0.frame.midX < $1.frame.midX })
    }

    func window(for rect: CGRect) -> MenuWindow? {
        guard rect.width > 1, rect.height > 1 else { return nil }
        let matches = items.filter { abs($0.frame.midX - rect.midX) < 3.0 && abs($0.frame.midY - rect.midY) < 4.0 }
        return matches.count == 1 ? matches[0] : nil
    }

    func byID(_ number: CGWindowID) -> MenuWindow? { items.first { $0.number == number } }
    var onScreen: Bool { items.contains(where: \.visible) }
}

struct IconLink: Codable, Sendable {
    var owner: String
    var window: CGWindowID
    var image: Data?
    var time: Date?
}

/// Only retain matches from this Control Center session and the same launch of each app.
/// Never persist a full screen, window title, accessibility description or menu contents.
struct MenuIndex: Codable, Sendable {
    var session = ""
    var checked: Set<String> = []
    var links: [IconLink] = []
    static var base: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "local.shouyishou.MenuFold", isDirectory: true)
            .appendingPathComponent("MenuIcons-v2.plist")
    }
    static func load(from url: URL = base) -> MenuIndex {
        guard let data = try? Data(contentsOf: url), data.count < 6_000_000,
              let decoded = try? PropertyListDecoder().decode(MenuIndex.self, from: data) else { return MenuIndex() }
        return decoded
    }
    func save(to url: URL = base) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let encoded = try PropertyListEncoder().encode(self)
        if (try? Data(contentsOf: url)) == encoded { return }
        try encoded.write(to: url, options: [.atomic])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
    func currentWindows(of app: RunningApp, in windows: MenuWindows) -> [MenuWindow] {
        guard session == windows.controlCenter else { return [] }
        return links.compactMap { $0.owner == app.token ? windows.byID($0.window) : nil }
    }
}

enum Extras {
    private static func read(_ object: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(object, key as CFString, &value) == .success else { return nil }
        return value
    }

    private static func geometry(_ item: AXUIElement) -> CGRect? {
        guard let pos = read(item, kAXPositionAttribute), CFGetTypeID(pos) == AXValueGetTypeID(),
              let size = read(item, kAXSizeAttribute), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var p = CGPoint.zero
        var s = CGSize.zero
        guard AXValueGetValue(pos as! AXValue, .cgPoint, &p),
              AXValueGetValue(size as! AXValue, .cgSize, &s), s.width > 1, s.height > 1 else { return nil }
        return CGRect(origin: p, size: s)
    }

    /// nil denotes a timed-out or unsupported client. Don't drop a good existing match on timeout.
    private static func items(_ pid: pid_t) -> [AXUIElement]? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.16)
        var bar: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(app, kAXExtrasMenuBarAttribute as CFString, &bar)
        if result == .noValue || result == .attributeUnsupported { return [] }
        guard result == .success, let bar, CFGetTypeID(bar) == AXUIElementGetTypeID() else { return nil }
        let extras = bar as! AXUIElement
        AXUIElementSetMessagingTimeout(extras, 0.16)
        return read(extras, kAXChildrenAttribute) as? [AXUIElement]
    }

    private static func windowIDs(_ pid: pid_t, _ windows: MenuWindows) -> [CGWindowID]? {
        guard let elements = items(pid) else { return nil }
        let ids: [CGWindowID] = elements.prefix(30).compactMap { item in
            AXUIElementSetMessagingTimeout(item, 0.14)
            guard let frame = geometry(item) else { return nil }
            return windows.window(for: frame)?.number
        }
        return !elements.isEmpty && ids.isEmpty ? nil : ids
    }

    /// A hidden app may still expose its menu-bar item through Accessibility, even
    /// when Control Center has removed the corresponding window. Never press a
    /// different app, or guess which item to invoke when there are multiple items.
    static func pressSingleItem(_ app: RunningApp) -> Bool {
        guard AXIsProcessTrusted(), let running = NSRunningApplication(processIdentifier: app.pid),
              running.bundleIdentifier == app.id,
              Int64((running.launchDate?.timeIntervalSince1970 ?? 0) * 1000) == app.birth,
              let extras = items(app.pid), extras.count == 1, let element = extras.first,
              read(element, kAXRoleAttribute) as? String == kAXMenuBarItemRole else { return false }
        AXUIElementSetMessagingTimeout(element, 0.8)
        return AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
    }

    static func press(_ app: RunningApp, window: CGWindowID) -> Bool {
        guard AXIsProcessTrusted(), let running = NSRunningApplication(processIdentifier: app.pid),
              running.bundleIdentifier == app.id,
              Int64((running.launchDate?.timeIntervalSince1970 ?? 0) * 1000) == app.birth,
              let extras = items(app.pid) else { return false }
        let latest = MenuWindows.read()
        for element in extras {
            guard let rect = geometry(element), latest.window(for: rect)?.number == window else { continue }
            AXUIElementSetMessagingTimeout(element, 0.7)
            return AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
        }
        return false
    }

    static func scan(_ apps: [RunningApp], windows: MenuWindows, previous: MenuIndex) async -> MenuIndex {
        let current = Set(apps.map(\.token))
        var next = previous.session == windows.controlCenter ? previous : MenuIndex()
        next.session = windows.controlCenter
        next.links.removeAll { !current.contains($0.owner) }
        next.checked.formIntersection(current)
        guard AXIsProcessTrusted(), !windows.items.isEmpty else { return next }
        let cached = next.links
        var results: [(String, [CGWindowID]?)] = []
        // Keep messaging off the UI thread. Limit simultaneous calls to unrelated applications.
        await withTaskGroup(of: (String, [CGWindowID]?).self) { group in
            var iter = apps.makeIterator()
            for _ in 0..<min(apps.count, 5) {
                if let a = iter.next() { group.addTask { (a.token, windowIDs(a.pid, windows)) } }
            }
            for await result in group {
                results.append(result)
                if let a = iter.next() { group.addTask { (a.token, windowIDs(a.pid, windows)) } }
            }
        }
        for (token, ids) in results {
            guard let ids else { continue }
            next.checked.insert(token)
            next.links.removeAll { $0.owner == token }
            for number in Set(ids) {
                var link = cached.first { $0.owner == token && $0.window == number } ?? IconLink(owner: token, window: number)
                link.window = number
                next.links.append(link)
            }
        }
        // Never guess at the owner of an ambiguous match.
        let unique = Dictionary(grouping: next.links, by: \.window)
        next.links.removeAll { unique[$0.window]?.count != 1 }
        next.links.sort { $0.window < $1.window }
        return next
    }
}

enum IconPhotos {
    /// Target a single status item window. Never capture the desktop, the app's windows, or a menu.
    static func update(_ index: MenuIndex, windows: MenuWindows, force: Bool) async -> MenuIndex {
        let pending = index.links.filter {
            force || $0.image == nil || ($0.time.map { -$0.timeIntervalSinceNow > 60 } ?? true)
        }
        guard !pending.isEmpty, index.session == windows.controlCenter, CGPreflightScreenCaptureAccess(),
              let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false) else { return index }
        var result = index
        for link in pending {
            guard !Task.isCancelled, let old = windows.byID(link.window),
                  let window = content.windows.first(where: { $0.windowID == link.window }),
                  window.owningApplication?.bundleIdentifier == "com.apple.controlcenter",
                  window.windowLayer == Int(CGWindowLevelForKey(.statusWindow)),
                  abs(window.frame.midX - old.frame.midX) <= 3, abs(window.frame.midY - old.frame.midY) <= 4,
                  (8...116).contains(window.frame.width), (16...48).contains(window.frame.height) else { continue }
            let opts = SCStreamConfiguration()
            opts.width = Int(window.frame.width * 2)
            opts.height = Int(window.frame.height * 2)
            opts.showsCursor = false
            opts.ignoreShadowsSingleWindow = true
            opts.shouldBeOpaque = false
            opts.captureResolution = .best
            let filter = SCContentFilter(desktopIndependentWindow: window)
            guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: opts),
                  let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]),
                  let pos = result.links.firstIndex(where: { $0.window == link.window && $0.owner == link.owner }) else { continue }
            result.links[pos].image = data
            result.links[pos].time = Date()
        }
        return result
    }
}
