import AppKit

struct MenuIcon: Identifiable {
    let id: String
    let appID: String
    let name: String
    let appIcon: NSImage
    let symbol: NSImage?
    let date: Date?
    let position: MenuWindow?
    let app: RunningApp
}

struct AppCard: Identifiable {
    let id: String
    let name: String
    let url: URL
    let icon: NSImage
    let useMenuIcon: Bool
    let app: RunningApp?
    let rule: AppRule?
    let symbols: [MenuIcon]
    let current: Bool
    let knownWithoutItem: Bool
    let menuVisible: Bool

    var hidden: Bool { rule?.allowed == false }
    var displayable: Bool { current && !hidden }
    var overflow: Bool { displayable && menuVisible && symbols.contains { $0.position?.visible == false } }
    var visible: Bool { displayable && symbols.contains { $0.position?.visible == true } }
    var independent: Bool { rule?.bundle.lowercased() == id }
    var status: String {
        if hidden { return "已隐藏" }
        if app == nil { return "未运行" }
        if overflow { return visible ? "部分放不下" : "空间不足" }
        if visible { return "菜单栏中" }
        if knownWithoutItem { return "暂无图标" }
        if rule == nil { return "系统管理" }
        return "允许显示"
    }
}

@MainActor final class Catalog {
    private struct Installed {
        let name: String
        let url: URL
        let image: NSImage
        let generic: Bool
    }
    private var installed = [String: Installed]()
    private var iconData = [Data: NSImage]()

    private func resolve(_ id: String, url: URL?, running: RunningApp?) -> Installed? {
        if let cached = installed[id], running == nil || (cached.url == running?.url && cached.name == running?.name) { return cached }
        guard let address = running?.url ?? url ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: id),
              address.isFileURL, address.pathExtension == "app",
              FileManager.default.fileExists(atPath: address.path) else { return nil }
        let name = running?.name ?? FileManager.default.displayName(atPath: address.path)
            .replacingOccurrences(of: ".app", with: "", options: [.anchored, .backwards])
        let bundle = Bundle(url: address)
        let generic = (bundle?.object(forInfoDictionaryKey: "CFBundleIconFile") as? String ?? "").isEmpty
            && (bundle?.object(forInfoDictionaryKey: "CFBundleIconName") as? String ?? "").isEmpty
        let info = Installed(name: name, url: address, image: NSWorkspace.shared.icon(forFile: address.path), generic: generic)
        installed[id] = info
        return info
    }
    func invalidate() { installed.removeAll(); iconData.removeAll() }

    func build(registry: Registry?, apps: [RunningApp], windows: MenuWindows,
               index: MenuIndex, recentlyChanged: Set<String>, previous: [String]) -> [AppCard] {
        let run = Dictionary(apps.map { ($0.id.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        var info = [String: (String, AppRule?)]()
        if let registry {
            for rule in registry.rules.values where !AppRule.protected(rule.bundle) {
                let id = rule.bundle.lowercased()
                if info[id] == nil || id == rule.key { info[id] = (rule.bundle, rule) }
            }
        }
        // Some helper apps provide their own glyph, yet share the host's system switch.
        for app in apps {
            let rule = registry?.owner(of: app.id)
            if rule != nil || index.links.contains(where: { $0.owner == app.token }) {
                info[app.id.lowercased()] = (app.id, rule)
            }
        }
        var cards = [AppCard]()
        if iconData.count > 180 { iconData.removeAll() }
        for (id, pair) in info {
            #if !CHECK
            if id == "local.shouyishou.confirmbar" { continue }
            #endif
            let active = run[id]
            let (bundle, rule) = pair
            guard !AppRule.protected(bundle),
                  let display = resolve(bundle, url: rule?.path, running: active) else { continue }
            let links = index.links.filter { $0.owner == active?.token }
            let checked = active.map { index.checked.contains($0.token) } ?? false
            let missing = checked && links.isEmpty && !recentlyChanged.contains(id)
            let isCurrent = active != nil && (!missing || rule?.allowed == false)
            var icons: [MenuIcon] = []
            if let active, isCurrent, rule?.allowed != false {
                let matches = links.compactMap { link -> (IconLink, MenuWindow)? in
                    guard let win = windows.byID(link.window), windows.controlCenter == index.session else { return nil }
                    return (link, win)
                }
                func symbol(_ data: Data?) -> NSImage? {
                    guard let data, data.count < 100_000 else { return nil }
                    if let cached = iconData[data] { return cached }
                    guard let img = NSImage(data: data) else { return nil }
                    iconData[data] = img
                    return img
                }
                if matches.isEmpty {
                    // An app launch or switch change may precede the system creating its status item.
                    icons.append(MenuIcon(id: id, appID: id, name: display.name,
                                          appIcon: display.image, symbol: nil, date: nil, position: nil, app: active))
                } else {
                    for (link, win) in matches {
                        icons.append(MenuIcon(id: "\(id)-\(link.window)", appID: id, name: display.name,
                                              appIcon: display.image, symbol: symbol(link.image), date: link.time,
                                              position: win, app: active))
                    }
                    icons.sort { ($0.position?.frame.midX ?? 0) < ($1.position?.frame.midX ?? 0) }
                }
            }
            cards.append(AppCard(id: id, name: display.name, url: display.url, icon: display.image,
                                 useMenuIcon: display.generic || rule?.bundle.lowercased() != id,
                                 app: active, rule: rule, symbols: icons, current: isCurrent,
                                 knownWithoutItem: missing, menuVisible: windows.onScreen))
        }
        // Keep cards still under the pointer after a click, even as the physical bar reflows.
        let rank = Dictionary(uniqueKeysWithValues: previous.enumerated().map { ($1, $0) })
        cards.sort {
            if $0.current != $1.current { return $0.current }
            let a = rank[$0.id] ?? Int.max, b = rank[$1.id] ?? Int.max
            if a != b { return a < b }
            let x = $0.symbols.first?.position?.frame.minX ?? .infinity
            let y = $1.symbols.first?.position?.frame.minX ?? .infinity
            if x != y { return x < y }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        return cards
    }
}
