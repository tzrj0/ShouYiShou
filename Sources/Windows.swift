import AppKit
import SwiftUI
import ServiceManagement

extension MenuFold {
    func installButton() {
        // A single control in a reachable slot. There is no spacer or hidden side.
        UserDefaults.standard.register(defaults: ["NSStatusItem Preferred Position IconShelf": 328])
        let status = NSStatusBar.system.statusItem(withLength: 16)
        status.autosaveName = "IconShelf"
        let button = status.button
        button?.image = NSImage(systemSymbolName: "square.grid.2x2.fill", accessibilityDescription: "收一收")?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .medium))
        button?.toolTip = "收一收 · 查看菜单栏图标"
        button?.target = self
        button?.action = #selector(buttonTapped(_:))
        button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item = status
    }

    @objc func buttonTapped(_ button: NSStatusBarButton) {
        peek.dismiss()
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            let menu = NSMenu()
            menu.addItem(entry("查看菜单栏图标", #selector(showCurrent)))
            menu.addItem(entry("已隐藏的图标…", #selector(showHidden)))
            let hover = entry("悬停显示隐藏图标", #selector(toggleHover))
            hover.state = hoverEnabled ? .on : .off
            menu.addItem(hover)
            menu.addItem(entry(pinned ? "取消固定图标栏" : "固定图标栏", #selector(togglePin)))
            if pinned {
                let overflow = entry("固定栏只补齐放不下的图标", #selector(toggleOverflow))
                overflow.state = pinOverflow ? .on : .off
                menu.addItem(overflow)
            }
            menu.addItem(.separator())
            menu.addItem(entry("设置…", #selector(openPreferences)))
            menu.addItem(entry("系统菜单栏设置…", #selector(openSystemSettings)))
            menu.addItem(.separator())
            menu.addItem(entry("退出收一收", #selector(quit)))
            menu.popUp(positioning: nil, at: .init(x: 0, y: button.isFlipped ? button.bounds.maxY + 4 : -4), in: button)
        } else if panel?.isVisible == true && panel?.isKeyWindow == true && panel?.attachedSheet == nil {
            closePanel()
        } else { showCurrent() }
    }

    private func entry(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        return i
    }

    func installMenus() {
        let main = NSMenu()
        let m = NSMenu(title: "收一收")
        m.addItem(entry("设置…", #selector(openPreferences), key: ","))
        m.addItem(entry("刷新菜单栏图标", #selector(reload), key: "r"))
        m.addItem(entry("关闭窗口", #selector(closePanel), key: "w"))
        m.addItem(.separator())
        m.addItem(entry("退出收一收", #selector(quit), key: "q"))
        main.addItem(withTitle: "收一收", action: nil, keyEquivalent: "").submenu = m
        let edit = NSMenu(title: "编辑")
        for (title, selector, key) in [("剪切", "cut:", "x"), ("拷贝", "copy:", "c"),
                                       ("粘贴", "paste:", "v"), ("全选", "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: Selector(selector), keyEquivalent: key)
        }
        main.addItem(withTitle: "编辑", action: nil, keyEquivalent: "").submenu = edit
        NSApp.mainMenu = main
    }

    @objc func openPanel() {
        peek.dismiss()
        if panel == nil {
            let w = NSWindow(contentRect: .init(x: 0, y: 0, width: 730, height: 586),
                             styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = "收一收"
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.isMovableByWindowBackground = true
            w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            w.delegate = self
            let host = NSHostingView(rootView: MainView(app: self))
            host.safeAreaRegions = []
            host.sizingOptions = []
            w.contentView = host
            w.contentMinSize = .init(width: 660, height: 480)
            w.setContentSize(.init(width: 730, height: 586))
            w.center()
            w.setFrameAutosaveName("MenuFoldCatalog")
            panel = w
        }
        refresh(force: true)
        observe()
        NSApp.activate(ignoringOtherApps: true)
        panel?.makeKeyAndOrderFront(nil)
    }

    @objc func closePanel() { panel?.performClose(nil) }
    @objc func showCurrent() { filter = .current; query = ""; openPanel() }
    @objc func showHidden() { filter = .hidden; query = ""; openPanel() }
    @objc func openPreferences() {
        openPanel()
        DispatchQueue.main.async { self.showSettings = true }
    }
    @objc func quit() { NSApp.terminate(nil) }

    @objc func toggleOverflow() { pinOverflow.toggle() }
    @objc func togglePin() {
        pinned.toggle()
        #if !CHECK
        UserDefaults.standard.set(pinned, forKey: "PinIcons")
        #endif
        if !pinned {
            floating?.orderOut(nil)
            floating?.contentView = nil
            floating = nil
            if panel?.isVisible != true { timer?.invalidate(); timer = nil }
            return
        }
        let window = NSPanel(contentRect: .init(x: 0, y: 0, width: 400, height: 55),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.level = .floating
        window.isFloatingPanel = true
        window.hidesOnDeactivate = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isMovableByWindowBackground = true
        window.hasShadow = true
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let host = NSHostingView(rootView: PinnedView(app: self))
        host.sizingOptions = []
        window.contentView = host
        floating = window
        refresh(force: true)
        observe()
        resizePin()
        positionPin()
        window.orderFrontRegardless()
    }

    func resizePin() {
        guard let window = floating else { return }
        let screen = (window.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let limit = max(1, Int((screen.width - 164) / 46))
        let count = max(1, pinnedItems.count)
        let rows = (count + limit - 1) / limit
        let columns = (count + rows - 1) / rows
        if columns != pinColumns { pinColumns = columns }
        let width = max(238, CGFloat(columns) * 46 + 132)
        let height = 56 + CGFloat(rows - 1) * 40
        let x = max(screen.minX + 6, min(screen.maxX - width - 6, window.frame.midX - width / 2))
        let y = max(screen.minY + 6, min(screen.maxY - height - 6, window.frame.maxY - height))
        let f = NSRect(x: x, y: y, width: width, height: height)
        if f != window.frame { window.setFrame(f, display: true) }
    }
    func positionPin() {
        guard let window = floating, let screen = (panel?.screen ?? item?.button?.window?.screen ?? NSScreen.main)?.visibleFrame else { return }
        resizePin()
        window.setFrameTopLeftPoint(.init(x: screen.maxX - window.frame.width - 16, y: screen.maxY - 8))
    }

    func confirm(_ name: String, _ text: String, _ button: String, action: @escaping () -> Void) {
        if panel?.isVisible != true { openPanel() }
        guard let panel, panel.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = name
        alert.informativeText = text
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: button)
        alert.beginSheetModal(for: panel) { choice in
            if choice == .alertSecondButtonReturn { action() }
        }
    }

    func clearImages() {
        preferSymbols = false
        for i in index.links.indices {
            index.links[i].image = nil
            index.links[i].time = nil
        }
        do { try index.save() }
        catch { tell("清理快照失败，请稍后重试。"); return }
        reload()
        showSettings = false
        tell("已移除本机的图标快照，改用 App 图标。")
    }

    func launch(_ url: URL) {
        guard url.isFileURL, url.pathExtension == "app" else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init()) { [weak self] _, err in
            if err != nil { DispatchQueue.main.async { self?.tell("无法打开这个 App，请刷新列表后再试。") } }
        }
    }
    func activate(_ icon: MenuIcon) {
        guard ax, let window = icon.position else { launch(icon.app.url); return }
        Task {
            let ok = await Task.detached { Extras.press(icon.app, window: window.number) }.value
            if !ok { tell("这个 App 不支持直接弹出菜单。点击下方的 App 图标可打开应用。") }
        }
    }

    @objc func openSystemSettings() {
        showSettings = false
        if !NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension")!) {
            tell("请打开「系统设置」里的「菜单栏」。")
        }
    }
    func changeLogin(_ on: Bool) {
        let service = SMAppService.mainApp
        if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems(); return }
        do {
            if on { try service.register() } else { try service.unregister() }
        } catch {
            tell("登录项未更改。请把收一收移到「应用程序」后再试。")
        }
        login = service.status
        if login == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    }

    func askAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        ax = AXIsProcessTrustedWithOptions(options as CFDictionary)
        if !ax { openPrivacy("Accessibility") }
        else { reload() }
    }
    func askPhotos() {
        capture = CGRequestScreenCaptureAccess()
        if !capture { openPrivacy("ScreenCapture") }
        else { preferSymbols = true; reload() }
    }
    private func openPrivacy(_ page: String) {
        showSettings = false
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(page)") {
            NSWorkspace.shared.open(url)
        }
    }
}
