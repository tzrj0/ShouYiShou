import AppKit
import ServiceManagement
import SwiftUI

enum Filter: String, CaseIterable, Identifiable {
    case current = "当前", hidden = "已隐藏", all = "全部 App"
    var id: String { rawValue }
}

struct Reappearance {
    let token: String
    let old: Set<CGWindowID>
    let expiry: Date
}

@main
@MainActor final class MenuFold: NSObject, NSApplicationDelegate, NSWindowDelegate, ObservableObject {
    var item: NSStatusItem!
    lazy var peek = PeekController(self)
    @Published var hoverEnabled = UserDefaults.standard.object(forKey: "HoverRevealsHidden") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(hoverEnabled, forKey: "HoverRevealsHidden")
            updateButtonHint()
            peek.configure()
        }
    }
    @Published var hoverOverflow = UserDefaults.standard.object(forKey: "HoverIncludesOverflow") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(hoverOverflow, forKey: "HoverIncludesOverflow")
            peek.dismiss()
        }
    }
    var panel: NSWindow?
    var floating: NSPanel?
    var timer: Timer?
    private var task: Task<Void, Never>?
    private var debounce: Task<Void, Never>?
    private let catalog = Catalog()
    private var lastData: Data?
    private var lastApps: [RunningApp] = []
    private var lastWindows = MenuWindows(controlCenter: "", items: [])
    private var registry: Registry?
    private var pending: Reappearance?
    private var recent = Set<String>()
    private var owned = Set(UserDefaults.standard.stringArray(forKey: "MenuFoldManagedApps") ?? [])
    private var lastChoice: AppRule?
    private var undoTask: Task<Void, Never>?
    var index = MenuIndex.load()

    @Published var hoveredID: String?
    @Published var filter: Filter = .current
    @Published var query = ""
    @Published var cards: [AppCard] = []
    @Published var pinned = false
    @Published var showSettings = false
    @Published var scanning = false
    @Published var ax = AXIsProcessTrusted()
    @Published var capture = CGPreflightScreenCaptureAccess()
    @Published var login: SMAppService.Status = .notRegistered
    @Published var notice = ""
    @Published var undoKey: String?
    @Published var problem: String?
    @Published var preferSymbols = UserDefaults.standard.object(forKey: "UseSymbols") as? Bool ?? true {
        didSet { UserDefaults.standard.set(preferSymbols, forKey: "UseSymbols") }
    }
    @Published var pinOverflow = UserDefaults.standard.bool(forKey: "PinOverflowOnly") {
        didSet {
            #if !CHECK
            UserDefaults.standard.set(pinOverflow, forKey: "PinOverflowOnly")
            #endif
            if pinned { resizePin() }
        }
    }
    @Published var pinColumns = 1
    var pinnedItems: [MenuIcon] {
        // Keep unknown items in the secondary row. This makes new items usable immediately,
        // including when Accessibility access has not been granted.
        if pinOverflow { return strip.filter { $0.position?.visible != true } }
        return strip
    }

    static func main() {
        let application = NSApplication.shared
        let controller = MenuFold()
        application.setActivationPolicy(.accessory)
        application.delegate = controller
        withExtendedLifetime(controller) { application.run() }
    }

    var current: [AppCard] { cards.filter(\.current) }
    var hidden: [AppCard] { cards.filter(\.hidden) }
    var managed: [AppRule] {
        guard let registry else { return [] }
        return owned.compactMap { registry.rules[$0] }.filter { !$0.allowed && $0.canEdit }
    }
    var strip: [MenuIcon] {
        current.flatMap(\.symbols).sorted {
            let x = $0.position?.frame.midX ?? .infinity
            let y = $1.position?.frame.midX ?? .infinity
            return x == y ? $0.name.localizedStandardCompare($1.name) == .orderedAscending : x < y
        }
    }
    var overflow: Int { lastWindows.onScreen ? strip.filter { $0.position?.visible == false }.count : 0 }

    func selection(_ tab: Filter) -> [AppCard] {
        switch tab {
        case .current: return current
        case .hidden: return hidden
        case .all: return cards
        }
    }
    var filtered: [AppCard] {
        let verb = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if verb.isEmpty { return selection(filter) }
        return cards.filter { $0.name.localizedStandardContains(verb) || $0.id.localizedStandardContains(verb) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if CHECK
        if CommandLine.arguments.contains("--preview-test") { runChecks(); return }
        #endif
        installMenus()
        installButton()
        updateButtonHint()
        peek.configure()
        login = SMAppService.mainApp.status
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(appsChanged),
            name: NSWorkspace.didLaunchApplicationNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(appsChanged),
            name: NSWorkspace.didTerminateApplicationNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(appsChanged),
            name: NSWorkspace.didWakeNotification, object: nil)
        #if CHECK
        runChecks()
        #else
        let automatic = NSAppleEventManager.shared().currentAppleEvent?
            .paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
        if UserDefaults.standard.bool(forKey: "PinIcons") { togglePin() }
        if !automatic && !CommandLine.arguments.contains("--menu-bar-only") { openPanel() }
        else { refresh() }
        #endif
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openPanel()
        return true
    }
    func applicationDidBecomeActive(_ notification: Notification) {
        login = SMAppService.mainApp.status
        if panel?.isVisible == true { refresh() }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationWillTerminate(_ notification: Notification) {
        peek.stop()
        task?.cancel()
        timer?.invalidate()
        debounce?.cancel()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }
    func applicationDidChangeScreenParameters(_ notification: Notification) {
        peek.dismiss()
        if pinned { positionPin() }
        appsChanged()
    }
    func windowWillClose(_ notification: Notification) {
        guard (notification.object as? NSWindow) === panel else { return }
        showSettings = false
        hoveredID = nil
        if !pinned { timer?.invalidate(); timer = nil }
    }
    @objc func appsChanged() {
        guard panel?.isVisible == true || pinned else { return }
        scheduleRefresh()
    }
    func scheduleRefresh(after delay: Double = 0.55) {
        debounce?.cancel()
        debounce = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            self?.refresh(force: true)
        }
    }
    func observe() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 2.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        t.tolerance = 0.6
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Keep the normal path lightweight. Only re-index the menu if the layout, permission,
    /// application set or system choices change, or when the user asks for a new snapshot.
    func refresh(force: Bool = false, newImages: Bool = false) {
        let data = try? SystemRules.data()
        let sys = MenuWindows.read()
        let canInspect = AXIsProcessTrusted()
        let canCapture = CGPreflightScreenCaptureAccess()
        let canWrite = ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 26
        let changed = lastData != data
        if changed || force || registry == nil {
            do {
                guard let data else { throw RuleProblem.unavailable }
                registry = try Registry(data: data)
                problem = canWrite ? nil : RuleProblem.format.localizedDescription
            } catch {
                registry = nil
                problem = error.localizedDescription
            }
        }
        let active = RunningApp.current(registry).sorted { $0.pid < $1.pid }
        guard force || newImages || changed || sys != lastWindows || active != lastApps ||
                ax != canInspect || capture != canCapture else { return }
        let movement = lastWindows != sys
        task?.cancel()
        ax = canInspect
        capture = canCapture
        lastData = data
        lastApps = active
        lastWindows = sys
        recent.formIntersection(Set(active.map { $0.id.lowercased() }))
        if let registry {
            saveOwned(owned.filter { registry.rules[$0]?.allowed == false })
            if let saved = lastChoice, saved != registry.rules[saved.key] {
                undoKey = nil
                lastChoice = nil
                notice = ""
            }
        }
        if index.session != sys.controlCenter { index = MenuIndex(session: sys.controlCenter) }
        // If we watched exactly one known status item come back, carry its preview across
        // the ID change. Never assign a new window on an ambiguous transition.
        if let p = pending, !canInspect {
            let inserted = sys.items.filter { !p.old.contains($0.number) }
            if p.expiry < Date() || inserted.count > 1 { pending = nil }
            else if let new = inserted.first, let i = index.links.firstIndex(where: { $0.owner == p.token }),
                    sys.byID(index.links[i].window) == nil,
                    !index.links.contains(where: { $0.window == new.number }),
                    index.links.filter({ $0.owner == p.token }).count == 1 {
                index.links[i].window = new.number
                pending = nil
            }
        }
        updateCards()
        scanning = canInspect || (canCapture && preferSymbols)
        let prior = index
        let usePhotos = canCapture && preferSymbols
        task = Task { @MainActor [weak self] in
            // AX reports final positions before Quartz finishes animating the menu.
            // Never publish an index collected across two different layouts.
            if canInspect && movement {
                do { try await Task.sleep(for: .milliseconds(195)) } catch { return }
                if MenuWindows.read() != sys {
                    self?.refresh(force: true, newImages: newImages)
                    return
                }
            }
            var match = await Extras.scan(active, windows: sys, previous: prior)
            guard !Task.isCancelled else { return }
            if canInspect && MenuWindows.read() != sys {
                self?.scheduleRefresh(after: 0.18)
                return
            }
            if usePhotos { match = await IconPhotos.update(match, windows: sys, force: newImages) }
            guard !Task.isCancelled, let self else { return }
            self.index = match
            if !match.links.isEmpty || canInspect { try? match.save() }
            self.updateCards(reorder: canInspect && prior.links.isEmpty && !match.links.isEmpty)
            self.scanning = false
        }
    }

    func updateCards(reorder: Bool = false) {
        cards = catalog.build(registry: registry, apps: lastApps, windows: lastWindows, index: index,
                              recentlyChanged: recent, previous: reorder ? [] : cards.map(\.id))
        if let hoveredID, !cards.contains(where: { $0.id == hoveredID }) { self.hoveredID = nil }
        updateButtonHint()
        if pinned { resizePin() }
    }

    @objc func reload() {
        catalog.invalidate()
        refresh(force: true, newImages: true)
    }

    private func saveOwned(_ keys: Set<String>) {
        if keys == owned { return }
        owned = keys
        UserDefaults.standard.set(keys.sorted(), forKey: "MenuFoldManagedApps")
    }

    func affected(_ card: AppCard) -> [AppCard] {
        guard let rule = card.rule else { return [] }
        return cards.filter { $0.rule?.key == rule.key && ($0.current || $0.id == rule.bundle.lowercased() || $0.id == card.id) }
    }

    func change(_ card: AppCard) {
        guard let rule = card.rule, rule.canEdit, problem == nil else { openSystemSettings(); return }
        let group = affected(card)
        let names = group.map(\.name).joined(separator: "、")
        if card.symbols.count > 1 && group.count == 1 {
            confirm("此 App 有多个菜单栏图标", "macOS 会一起更改「\(card.name)」的 \(card.symbols.count) 个图标。", card.hidden ? "一起显示" : "一起隐藏") { [weak self] in
                self?.apply([rule], allow: !rule.allowed, label: card.name)
            }
        } else if group.count > 1 || !card.independent {
            let action = card.hidden ? "一起显示" : "一起隐藏"
            confirm("这些图标共用一个系统开关", "macOS 会同时更改\(names)的菜单栏图标。其他开关保持原样。", action) { [weak self] in
                self?.apply([rule], allow: !rule.allowed, label: names)
            }
        } else {
            apply([rule], allow: !rule.allowed, label: card.name)
        }
    }

    func apply(_ rules: [AppRule], allow: Bool, label: String, offerUndo: Bool = true) {
        do {
            let existing = MenuWindows.read()
            let result = try SystemRules.apply(rules, allow: allow)
            let ids = Set(rules.map(\.key))
            let affected = cards.filter { card in card.rule.map { ids.contains($0.key) } ?? false }
            recent.formUnion(affected.filter { $0.current }.map(\.id))
            if allow && affected.count == 1, let host = affected.first?.app {
                pending = Reappearance(token: host.token, old: Set(existing.items.map(\.number)),
                                       expiry: Date().addingTimeInterval(1.9))
            } else { pending = nil }
            let wasOurs = ids.isSubset(of: owned)
            saveOwned(allow ? owned.subtracting(ids) : owned.union(ids))
            registry = result
            refresh(force: true)
            scheduleRefresh(after: 0.72)
            let canUndo = offerUndo && rules.count == 1 && (!allow || wasOurs)
            tell(allow ? "已允许显示「\(label)」" : "已隐藏「\(label)」", undo: canUndo ? rules[0].key : nil)
        } catch {
            refresh(force: true)
            tell(error.localizedDescription)
        }
    }

    func undo() {
        guard let key = undoKey, let rule = registry?.rules[key], rule == lastChoice, let entry = cards.first(where: { $0.rule?.key == key })
        else { tell("开关已变化，请刷新查看。"); return }
        apply([rule], allow: !rule.allowed, label: entry.name, offerUndo: false)
    }

    @objc func restoreManaged() {
        let rules = managed
        guard !rules.isEmpty else { return }
        confirm("恢复在收一收里隐藏的 \(rules.count) 个 App？",
                "系统里原本关闭的开关会保持不变。菜单栏放不下的图标仍可在这里查看。", "恢复显示") { [weak self] in
            self?.apply(rules, allow: true, label: "\(rules.count) 个 App", offerUndo: false)
        }
    }

    func tell(_ text: String, undo: String? = nil) {
        undoTask?.cancel()
        notice = text
        undoKey = undo
        lastChoice = undo.flatMap { registry?.rules[$0] }
        undoTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(6)) } catch { return }
            self?.notice = ""
            self?.undoKey = nil
            self?.lastChoice = nil
        }
    }
}
