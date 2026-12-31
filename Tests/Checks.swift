#if CHECK
import AppKit
import SwiftUI

extension MenuFold {
    @MainActor func runChecks() {
        precondition(Bundle.main.bundleIdentifier == "local.shouyishou.MenuFold.HoverCheck")
        let args = CommandLine.arguments
        let result = args.firstIndex(of: "--test-output").map { URL(fileURLWithPath: args[$0 + 1], isDirectory: true) }
        var lines = ""
        @MainActor func log(_ s: String) {
            print(s)
            lines += s + "\n"
            if let result { try? lines.write(to: result.appendingPathComponent("results.txt"), atomically: true, encoding: .utf8) }
        }
        @MainActor func shot(_ title: String, _ w: NSWindow?) {
            guard let result, let view = w?.contentView else { return }
            view.layoutSubtreeIfNeeded()
            let r = view.bounds
            guard let rep = view.bitmapImageRepForCachingDisplay(in: r) else { return }
            view.cacheDisplay(in: r, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: result.appendingPathComponent(title + ".png"))
        }
        @MainActor func verify(_ value: Bool, _ s: String) {
            log((value ? "PASS " : "FAIL ") + s)
        }
        if let result {
            index = MenuIndex.load(from: result.appendingPathComponent("session.plist"))
        }
        if args.contains("--preview-test") {
            refresh()
            do {
                try checkGate()
                try checkFormat()
                log("PASS hover timing, placement and rule preservation")
                let real = peekGroups()
                let items = real.filter(\.isHidden).flatMap(\.entries)
                verify(Set(items.map { $0.card.id }) == Set(hidden.map(\.id)), "hidden section matches disabled icons")
                log("hidden count \(hidden.count), images \(items.filter{$0.preview != nil}.count)")
                @MainActor func render(_ groups: [PeekGroup], label: String, width: CGFloat = 1440, hover: Int? = nil) {
                    let screen = CGRect(x: 0, y: 0, width: width, height: 900)
                    let anchor = CGRect(x: width - 80, y: 867, width: 32, height: 33)
                    let layout = PeekLayout(titles: groups.map { $0.entries.map { $0.card.name } }, anchor: anchor, screen: screen)
                    let list = groups.flatMap(\.entries)
                    let active = hover.flatMap { list.indices.contains($0) ? list[$0].id : nil }
                    let view = PeekView(app: self, groups: groups, layout: layout, focused: active)
                    let raster = ImageRenderer(content: view.environment(\.displayScale, 2))
                    raster.scale = 2
                    guard let image = raster.cgImage else { log("FAIL render " + label); return }
                    verify(image.width == Int(layout.size.width * 2) && image.height == Int(layout.size.height * 2), "render " + label + " \(layout.size)")
                    guard let result else { return }
                    let rep = NSBitmapImageRep(cgImage: image)
                    rep.size = layout.size
                    try? rep.representation(using: .png, properties: [:])?.write(to: result.appendingPathComponent(label + ".png"))
                }
                let selected = items.firstIndex { $0.card.name == "ChatGPT Dot" } ?? 0
                render(real, label: "full", hover: selected)
                if items.count >= 3 {
                    let example = Array(items[max(0, selected-1)...].prefix(3))
                    render([PeekGroup(isHidden: true, entries: example)], label: "trio", hover: 1)
                }
                render(real, label: "narrow", width: 440, hover: selected)
                render([], label: "empty")
                if let example = items.first ?? cards.first.map({ PeekEntry(card: $0, icon: nil, preview: nil, date: nil) }) {
                    let names = ["短名称", "Microsoft Remote Desktop", "菜单栏图标辅助工具专业版", "A Very Long Example of a Menu Bar App Name"]
                    let samples = names.enumerated().map { i, name -> PeekEntry in
                        let asset = NSImage(systemSymbolName: ["leaf", "display", "square.grid.2x2", "globe"][i],
                                            accessibilityDescription: nil) ?? example.card.icon
                        let card = AppCard(id: "sample-\(i)", name: name, url: example.card.url,
                                           icon: asset, useMenuIcon: false, app: nil, rule: nil,
                                           symbols: [], current: true, knownWithoutItem: false, menuVisible: false)
                        return PeekEntry(card: card, icon: nil, preview: nil, date: nil)
                    }
                    render([PeekGroup(isHidden: true, entries: samples)], label: "long", hover: 1)
                    render([PeekGroup(isHidden: true, entries: Array(samples.prefix(1))),
                            PeekGroup(isHidden: false, entries: Array(samples.suffix(3)))],
                           label: "sections", width: 370, hover: 2)
                    render([PeekGroup(isHidden: false, entries: Array(samples.prefix(1)))], label: "one", hover: 0)
                }
                log("DONE")
            } catch { log("ERROR \(error)") }
            NSApp.terminate(nil)
            return
        }
        if args.contains("--hover-live") {
            refresh()
            Task { @MainActor in
                var state = "warming"
                var lastTilePoint: CGPoint?
                var settled = 0
                var samples = 0
                for _ in 0..<1100 {
                    try? await Task.sleep(for: .milliseconds(110))
                    let now = "\(String(describing: item.button?.window?.frame)) occ \(item.button?.window?.occlusionState.rawValue ?? 0) hover \(String(describing: peek.window?.frame))"
                    if args.contains("--tile-test"), let w = peek.window, w.frame.contains(NSEvent.mouseLocation) {
                        let pt = NSEvent.mouseLocation
                        if lastTilePoint != pt { lastTilePoint = pt; settled = 0 }
                        settled += 1
                        if settled == 3 {
                            samples += 1
                            shot("tile-\(samples)", w)
                            log("sampled tile \(samples)")
                        }
                    }
                    if now != state {
                        log(now)
                        state = now
                        if peek.window != nil { shot("hover-live", peek.window) }
                        else if samples > 0 { break }
                    }
                }
                NSApp.terminate(nil)
            }
            return
        }
        if args.contains("--interactive-test") {
            openPanel()
            DispatchQueue.main.asyncAfter(deadline: .now() + 180) { NSApp.terminate(nil) }
            return
        }
        let bootstrap = index
        log("AX \(ax) SC \(capture) cached icons \(index.links.count)")
        Task { @MainActor in
            do {
                try checkFormat()
                try checkGate()
                log("PASS isolated preferences format, aliases, update and preservation")
                openPanel()
                try await Task.sleep(for: .milliseconds(950))
                for _ in 0..<20 where scanning { try await Task.sleep(for: .milliseconds(100)) }
                verify(problem == nil && !cards.isEmpty, "read live rules: \(problem ?? "OK")")
                log("cards \(cards.count) running \(current.count) strip \(strip.count) overflow \(overflow) photos \(strip.filter{$0.symbol != nil}.count)")
                verify(!cards.contains { AppRule.isManager($0.id) }, "exclude manager")
                verify(Set(cards.map(\.id)).count == cards.count, "no duplicate cards")
                verify(strip.count == current.flatMap(\.symbols).count && strip.allSatisfy { icon in !hidden.contains(where: {$0.id == icon.appID}) }, "shelf contains allowed icons only")
                if let a = current.first {
                    query = a.name
                    verify(filtered.contains(where: { $0.id == a.id }), "search")
                    query = ""
                }
                shot("catalog", panel)
                peek.stop()
                let before = try Registry(data: SystemRules.data())
                let section = peekGroups()
                verify(Set(section.filter(\.isHidden).flatMap(\.entries).map { $0.card.id }) == Set(hidden.map(\.id)), "all and only hidden apps in the hidden section")
                verify(section.filter { !$0.isHidden }.flatMap(\.entries).allSatisfy { !$0.card.hidden && $0.icon?.position?.visible == false }, "no visible or unknown items included")
                log("hidden count \(hidden.count), images \(section.flatMap(\.entries).filter{$0.preview != nil}.count)")
                let frame = item.button!.window!.frame
                let screen = item.button!.window!.screen?.frame ?? NSScreen.screens[0].frame
                peek.present(anchor: frame, screen: screen)
                try await Task.sleep(for: .milliseconds(270))
                verify(peek.window?.isVisible == true && peek.window?.isKeyWindow == false, "nonactivating preview")
                log("status \(frame) popup \(String(describing: peek.window?.frame))")
                verify(peek.window.map { screen.contains($0.frame) && $0.frame.maxY < frame.minY } ?? false, "placement just below the menu bar")
                shot("peek", peek.window)
                peek.dismiss()
                let afterPeek = try Registry(data: SystemRules.data())
                verify(before.rules.allSatisfy { afterPeek.rules[$0.key]?.allowed == $0.value.allowed }, "peek never changes a system switch")
                verify(peek.window == nil, "preview closed")
                togglePin()
                try await Task.sleep(for: .milliseconds(330))
                verify(floating?.isVisible == true, "pin appears")
                shot("pin", floating)
                pinOverflow = true
                try await Task.sleep(for: .milliseconds(250))
                shot("pin-extra", floating)
                verify(pinnedItems.allSatisfy { $0.position?.visible != true }, "overflow-only pin omits native visible icons")
                pinOverflow = false
                verify(pinnedItems.count == strip.count, "full pin includes every non-hidden item")
                togglePin()
                filter = .all
                try await Task.sleep(for: .milliseconds(300))
                shot("all", panel)
                filter = .hidden
                try await Task.sleep(for: .milliseconds(260))
                shot("hidden", panel)
                filter = .current
                panel?.appearance = NSAppearance(named: .darkAqua)
                try await Task.sleep(for: .milliseconds(420))
                shot("dark", panel)
                panel?.appearance = NSAppearance(named: .aqua)
                if args.contains("--fixture") {
                    // Never exercise a real app's switch. Require our dedicated test fixture and its exact key.
                    let only = "local.shouyishou.confirmbar"
                    let before = try Registry(data: SystemRules.data())
                    guard let target = cards.first(where: { $0.id == only && $0.current }),
                          let entry = target.rule, entry.key == only, entry.allowed, entry.sources == ["local.shouyishou.ConfirmBar"],
                          affected(target).count == 1 else { throw RuleProblem.changed }
                    log("testing fixture only")
                    change(target)
                    try await Task.sleep(for: .milliseconds(1150))
                    let during = try Registry(data: SystemRules.data())
                    let changedIDs = before.rules.keys.filter { before.rules[$0]?.allowed != during.rules[$0]?.allowed }
                    verify(changedIDs == [only] && during.rules[only]?.allowed == false, "only selected fixture hidden")
                    verify(!strip.contains { $0.appID == only } && hidden.contains { $0.id == only }, "fixture moves to hidden")
                    verify(managed.contains { $0.key == only }, "managed set includes test entry")
                    filter = .hidden
                    try await Task.sleep(for: .milliseconds(260))
                    shot("hidden-one", panel)
                    filter = .current
                    if undoKey == only { undo() }
                    try await Task.sleep(for: .milliseconds(1050))
                    var after = try Registry(data: SystemRules.data())
                    verify(after.rules[only]?.allowed == true && !hidden.contains(where: { $0.id == only }), "undo restores visibility")
                    if let rule = after.rules[only], !rule.allowed {
                        after = try SystemRules.apply([rule], allow: true)
                        refresh(force: true)
                    }
                    verify(before.rules.allSatisfy { after.rules[$0.key]?.allowed == $0.value.allowed }, "all original switches unchanged")
                    verify(strip.contains { $0.appID == only }, "restored fixture back in overview")
                    shot("restored", panel)
                }
                if args.contains("--no-index") {
                    index = MenuIndex()
                    reload()
                    try await Task.sleep(for: .milliseconds(420))
                    log("no index current \(current.count) total \(cards.count)")
                    shot("unindexed", panel)
                    index = bootstrap
                    reload()
                }
                closePanel()
                try await Task.sleep(for: .milliseconds(140))
                verify(panel?.isVisible == false, "close keeps status app running")
                _ = applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
                try await Task.sleep(for: .milliseconds(400))
                verify(panel?.isVisible == true, "reopen")
                log("DONE")
            } catch { log("ERROR \(error)") }
            NSApp.terminate(nil)
        }
    }

    func checkGate() throws {
        var gate = HoverGate()
        func sample(_ time: Double, _ button: Bool, _ panel: Bool = false, _ held: Bool = false, _ menu: Bool = false) -> HoverGate.Effect {
            gate.advance(time: time, onButton: button, inPanel: panel, pressed: held, trackingMenu: menu)
        }
        precondition(sample(0, true) == .none)
        precondition(sample(0.1, false) == .none)
        precondition(sample(0.21, true) == .none)
        precondition(sample(0.3, true) == .none)
        precondition(sample(0.42, true) == .open)
        precondition(sample(0.51, false) == .none)
        precondition(sample(0.7, false, true) == .none)
        precondition(sample(5, false, true) == .none)
        precondition(sample(6, false, false, false, true) == .none)
        precondition(sample(7, false) == .none)
        precondition(sample(7.35, false) == .close)
        gate.reset(waitForExit: true)
        precondition(sample(8, true) == .none && sample(10, true) == .none)
        precondition(sample(10.2, false) == .none)
        precondition(sample(11, true, false, true) == .none)
        precondition(sample(11.9, true) == .none && sample(12.2, true) == .open)
        let standard = PeekLayout.Section(titles: ["ChatGPT", "ChatGPT Dot", "Claude"], limit: 760)
        precondition(standard.columns.count == 3 && standard.rowHeights == [PeekLayout.tileHeight])
        let label = ("ChatGPT Dot" as NSString).size(withAttributes: [.font: PeekLayout.font]).width
        let innerPadding = (standard.columns[1] - PeekLayout.gap - label) / 2
        precondition(innerPadding >= PeekLayout.labelInset && standard.columns[1] > standard.columns[0])
        let long = PeekLayout.Section(titles: Array(repeating: "Tool", count: 8) + ["A particularly long application"], limit: 760)
        precondition(long.columns.count == 5 && long.rowHeights == [PeekLayout.tileHeight, PeekLayout.tileHeight + PeekLayout.extraLine])
        for w: CGFloat in [276, 320, 370, 440, 640, 800, 1440] {
            let frame = CGRect(x: 0, y: 0, width: w, height: 740)
            let anchor = CGRect(x: w - 36, y: 707, width: 32, height: 33)
            for n in [1, 2, 3, 4, 7, 8, 9, 10, 17, 64] {
                let names = (0..<n).map { $0 % 7 == 6 ? "特别长的菜单栏工具名称示例" : "Tool" }
                let layout = PeekLayout(titles: [names], anchor: anchor, screen: frame)
                let section = layout.sections[0]
                let cols = section.columns.count
                precondition(frame.contains(layout.frame) && (1...8).contains(cols))
                precondition(section.columns.reduce(0, +) + PeekLayout.outerInset * 2 <= layout.size.width)
                precondition(section.rowHeights.count == (n + cols - 1) / cols)
                precondition(layout.contentHeight == section.rowHeights.reduce(0,+) + PeekLayout.outerInset * 2 + PeekLayout.headerHeight + PeekLayout.headerGap)
                precondition(layout.size.height <= 445)
            }
        }
        for x: CGFloat in [-1440, -25, 0, 1200] {
            let screen = NSRect(x:x,y:-100,width:1440,height:900)
            for left in [x, x+615, x+1405] {
                for counts in [[], [1], [8], [8, 3], [36, 52]] {
                    let f = NSRect(x:left,y:770,width:32,height:30)
                    let l = PeekLayout(titles:counts.map { Array(repeating: "Preview", count: $0) },anchor:f,screen:screen)
                    precondition(screen.contains(l.frame))
                    precondition(l.bridge.contains(.init(x:f.midX,y:f.minY-3)))
                }
            }
        }
    }
    func checkFormat() throws {
        func encoded(_ payload: [[String: Any]]) throws -> Data {
            try PropertyListSerialization.data(fromPropertyList: payload, format: .binary, options: 0)
        }
        func pair(_ name: String, _ allowed: Bool, extra: String? = nil) -> [[String: Any]] {
            let owner = ["bundle":["_0": name]]
            let all = [owner] + (extra.map { [["bundle":["_0": $0]]] } ?? [])
            return [owner, ["isAllowed":allowed, "location":owner, "menuItemLocations": all, "otherField":"preserve"]]
        }
        let sample = pair("test.a",true,extra:"test.helper") + pair("test.b",false) + pair("com.apple.controlcenter",true)
        let original = try Registry(data: encoded(sample))
        precondition(original.owner(of: "test.helper")?.key == "test.a")
        let updated = try original.encoding(changes:["test.a":false])
        let restored = try Registry(data: updated).encoding(changes:["test.a":true])
        let object = try PropertyListSerialization.propertyList(from: restored, format: nil) as! NSArray
        precondition(object == sample as NSArray)
        do { _ = try original.encoding(changes: ["com.apple.controlcenter": false]); fatalError() } catch RuleProblem.protectedItem { }
        do { _ = try Registry(data: encoded(Array(sample.dropLast()))); fatalError() } catch RuleProblem.format { }
        do { _ = try Registry(data: encoded(sample + sample)); fatalError() } catch RuleProblem.format { }
        let shared = try Registry(data: encoded(sample + pair("test.c",true,extra:"test.helper")))
        precondition(shared.owner(of:"test.helper") == nil)
    }
}
#endif
