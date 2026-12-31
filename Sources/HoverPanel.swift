import AppKit
import SwiftUI

/// The pop-up never changes an application's visibility. Hidden apps need not have a
/// live menu-bar window. Their last matching icon or the application icon is sufficient.
struct PeekEntry: Identifiable {
    let card: AppCard
    let icon: MenuIcon?
    let preview: NSImage?
    let date: Date?
    var id: String { icon?.id ?? card.id }
}

struct PeekGroup: Identifiable {
    let isHidden: Bool
    let entries: [PeekEntry]
    var id: Bool { isHidden }
    var label: String { isHidden ? "已隐藏" : "菜单栏放不下" }
}

extension MenuFold {
    func peekGroups() -> [PeekGroup] {
        // Unknown positions are not evidence of overflow. Never fill this panel with
        // every running app just because the user hasn't granted Accessibility.
        let off = hidden.sorted {
            if ($0.app == nil) != ($1.app == nil) { return $0.app != nil }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }.map { card -> PeekEntry in
            let saved = index.links.first { $0.owner == card.app?.token && $0.image != nil }
            let picture = preferSymbols ? saved?.image.flatMap { NSImage(data: $0) } : nil
            return PeekEntry(card: card, icon: nil, preview: picture, date: saved?.time)
        }
        var sections = [PeekGroup]()
        if !off.isEmpty { sections.append(PeekGroup(isHidden: true, entries: off)) }
        if hoverOverflow && overflow > 0 {
            let extra = strip.compactMap { icon -> PeekEntry? in
                guard icon.position?.visible == false,
                      let card = cards.first(where: { $0.id == icon.appID && !$0.hidden }) else { return nil }
                return PeekEntry(card: card, icon: icon, preview: preferSymbols ? icon.symbol : nil, date: icon.date)
            }
            if !extra.isEmpty { sections.append(PeekGroup(isHidden: false, entries: extra)) }
        }
        return sections
    }

    func usePeekEntry(_ entry: PeekEntry, appOnly: Bool = false) {
        peek.dismiss()
        let card = entry.card
        if !appOnly && ax, let target = card.app {
            let number = entry.icon?.position?.number
            Task {
                let ok = await Task.detached {
                    if let number { return Extras.press(target, window: number) }
                    return Extras.pressSingleItem(target)
                }.value
                if !ok { launch(card.url) }
            }
        } else {
            launch(card.url)
        }
    }

    @objc func toggleHover() { hoverEnabled.toggle() }

    func updateButtonHint() {
        let hint = "收一收 · \(strip.count) 个允许显示的图标 · \(hidden.count) 个已隐藏"
        item?.button?.toolTip = hoverEnabled ? nil : hint
        item?.button?.setAccessibilityHelp(hoverEnabled ? "悬停查看隐藏图标，点按打开管理窗口" : hint)
    }
}

/// Pure timing logic, independent of which screen hosts the app button.
struct HoverGate {
    enum Effect { case none, open, close }
    static let dwell: TimeInterval = 0.20
    static let grace: TimeInterval = 0.34
    private var entered: TimeInterval?
    private var left: TimeInterval?
    private(set) var presented = false
    private(set) var suppressed = false

    mutating func reset(waitForExit: Bool) {
        entered = nil
        left = nil
        presented = false
        suppressed = waitForExit
    }

    mutating func advance(time: TimeInterval, onButton: Bool, inPanel: Bool, pressed: Bool, trackingMenu: Bool) -> Effect {
        if !onButton { suppressed = false }
        if presented {
            if onButton || inPanel || trackingMenu {
                left = nil
                return .none
            }
            if left == nil { left = time }
            if pressed || time - (left ?? time) >= Self.grace {
                reset(waitForExit: false)
                return .close
            }
        } else if onButton && !suppressed && !pressed && !trackingMenu {
            if entered == nil { entered = time }
            if time - (entered ?? time) >= Self.dwell {
                presented = true
                return .open
            }
        } else { entered = nil }
        return .none
    }
}

struct PeekLayout {
    static let font = NSFont.systemFont(ofSize: 11, weight: .medium)
    static let tileHeight: CGFloat = 66
    static let extraLine: CGFloat = 14
    static let minimumColumn: CGFloat = 76
    static let maximumColumn: CGFloat = 132
    static let gap: CGFloat = 4
    static let labelInset: CGFloat = 10
    static let outerInset: CGFloat = 10
    static let headerGap: CGFloat = 6
    static let headerHeight: CGFloat = 24
    static let dividerHeight: CGFloat = 13
    struct Section {
        let columns: [CGFloat]
        let rowHeights: [CGFloat]

        init(titles: [String], limit: CGFloat) {
            let measures = titles.map { ($0 as NSString).size(withAttributes: [.font: PeekLayout.font]).width }
            let widths = PeekLayout.columns(for: measures, limit: limit)
            let n = max(1, widths.count)
            var heights = Array(repeating: PeekLayout.tileHeight, count: (titles.count + n - 1) / n)
            for (i, length) in measures.enumerated() {
                if length + 2 > PeekLayout.labelWidth(in: widths[i % n]) {
                    heights[i / n] = PeekLayout.tileHeight + PeekLayout.extraLine
                }
            }
            columns = widths
            rowHeights = heights
        }
    }

    let sections: [Section]
    let contentHeight: CGFloat
    let size: CGSize
    let frame: CGRect
    let bridge: CGRect

    /// Measure once before showing the panel. The label and its hover target
    /// keep their dimensions as the pointer travels between neighbouring icons.
    static func labelWidth(in width: CGFloat) -> CGFloat {
        max(1, width - gap - 2 * labelInset)
    }

    static func preferredWidth(_ label: CGFloat) -> CGFloat {
        // Allow for SwiftUI's text rounding and align tile centres on whole points.
        let width = ceil((label + 2 * labelInset + gap + 2) / 2) * 2
        return min(maximumColumn, max(minimumColumn, width))
    }

    /// Use only the columns needed, and balance wrapped rows (e.g. 5 + 4, not 8 + 1).
    /// Each column can grow independently, so a long name doesn't widen every cell.
    static func columns(for labels: [CGFloat], limit: CGFloat) -> [CGFloat] {
        guard !labels.isEmpty else { return [] }
        let widths = labels.map(preferredWidth)
        let capacity = max(1, min(8, Int(limit / minimumColumn), widths.count))
        for n in stride(from: capacity, through: 1, by: -1) {
            let rows = (widths.count + n - 1) / n
            guard n == (widths.count + rows - 1) / rows else { continue }
            var result = Array(repeating: CGFloat.zero, count: n)
            for (i, width) in widths.enumerated() {
                result[i % n] = max(result[i % n], width)
            }
            if result.reduce(0, +) <= limit { return result }
        }
        return [limit]
    }

    init(titles: [[String]], anchor: CGRect, screen: CGRect) {
        let limit = max(1, min(760, screen.width - 2 * Self.outerInset - 24))
        sections = titles.map { Section(titles: $0, limit: limit) }
        let widest = sections.map { $0.columns.reduce(0, +) }.max() ?? 0
        let width = min(limit, max(titles.isEmpty ? 236 : 196, widest)) + 2 * Self.outerInset
        var height = 2 * Self.outerInset
        if titles.isEmpty { height += Self.headerHeight + 30 }
        for section in sections {
            height += Self.headerHeight + Self.headerGap + section.rowHeights.reduce(0, +)
        }
        height += CGFloat(max(0, titles.count - 1)) * Self.dividerHeight
        contentHeight = height
        let top = min(anchor.minY - 5, screen.maxY - 6)
        let visibleHeight = min(height, max(92, top - screen.minY - 14), 445)
        let x = max(screen.minX + 10, min(screen.maxX - width - 10, (anchor.midX - width / 2).rounded()))
        size = CGSize(width: width, height: visibleHeight)
        frame = CGRect(x: x, y: top - visibleHeight, width: width, height: visibleHeight)
        // The 5 pt air gap beneath the menu bar must not act as a dead zone.
        bridge = CGRect(x: x, y: top - 2, width: width, height: max(0, anchor.minY - top + 3))
    }
}

@MainActor final class PeekController: NSObject {
    private weak var app: MenuFold?
    private var tracking: NSTrackingArea?
    private var timer: Timer?
    private var gate = HoverGate()
    private var menuDepth = 0
    private var bridge = CGRect.zero
    private var anchor = CGRect.zero
    private(set) var window: NSPanel?
    private var lastPoint: NSPoint?

    init(_ owner: MenuFold) { app = owner; super.init() }

    func configure() {
        stop()
        guard let app, app.hoverEnabled, let button = app.item?.button else { return }
        let area = NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
                                  owner: self, userInfo: nil)
        button.addTrackingArea(area)
        tracking = area
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(menuStarted), name: NSMenu.didBeginTrackingNotification, object: nil)
        center.addObserver(self, selector: #selector(menuEnded), name: NSMenu.didEndTrackingNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(spaceChanged),
            name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        gate.reset(waitForExit: false)
        schedule(0.14)
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let tracking { app?.item?.button?.removeTrackingArea(tracking) }
        tracking = nil
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        menuDepth = 0
        dismiss()
        lastPoint = nil
    }

    @objc private func menuStarted() { menuDepth += 1 }
    @objc private func menuEnded() { menuDepth = max(0, menuDepth - 1) }
    @objc private func spaceChanged() { dismiss() }
    @objc func mouseEntered(with event: NSEvent) { sample() }
    @objc func mouseExited(with event: NSEvent) { sample() }

    private func schedule(_ seconds: TimeInterval) {
        timer?.invalidate()
        guard tracking != nil else { return }
        let t = Timer(timeInterval: seconds, target: self, selector: #selector(tick(_:)), userInfo: nil, repeats: false)
        t.tolerance = seconds * 0.14
        timer = t
        RunLoop.main.add(t, forMode: .common)
    }

    @objc private func tick(_ timer: Timer) { sample() }

    /// On Tahoe the remote status item may not forward tracking events. The fallback only
    /// compares the current pointer position with our own windows. No global input monitor.
    @objc private func sample() {
        guard tracking != nil, let app, app.hoverEnabled else { return }
        let point = NSEvent.mouseLocation
        var soon = false
        defer { schedule(soon || window != nil ? 0.043 : 0.15) }
        guard let control = app.item?.button?.window, let screen = control.screen,
              control.isVisible, control.occlusionState.contains(.visible),
              screen.frame.intersects(control.frame), control.frame.minY > screen.frame.midY else {
            if window != nil { dismiss() }
            gate.reset(waitForExit: false)
            return
        }
        let rect = control.frame
        let onButton = rect.insetBy(dx: 0, dy: -0.75).contains(point)
        soon = onButton
        if window != nil && (abs(anchor.midX - rect.midX) > 2 || abs(anchor.minY - rect.minY) > 2) {
            if screen.frame.contains(point) && abs(anchor.midX - rect.midX) < 80 {
                anchor = rect
            } else { dismiss(); return }
        }
        if !onButton && window == nil && lastPoint == point && !gate.suppressed { return }
        lastPoint = point
        let inside = window.map { $0.frame.insetBy(dx: -3, dy: -3).contains(point) || bridge.contains(point) } ?? false
        let busy = NSEvent.pressedMouseButtons != 0 || NSEvent.modifierFlags.contains(.command)
        switch gate.advance(time: ProcessInfo.processInfo.systemUptime, onButton: onButton, inPanel: inside,
                            pressed: busy, trackingMenu: menuDepth > 0 || app.panel?.attachedSheet != nil) {
        case .open:
            app.refresh()
            present(anchor: rect, screen: screen.frame)
        case .close: dismiss(waitForExit: false)
        case .none: break
        }
    }

    func present(anchor: CGRect, screen: CGRect) {
        guard let app, screen.intersects(anchor), anchor.minY > screen.midY else { dismiss(); return }
        let sections = app.peekGroups()
        let layout = PeekLayout(titles: sections.map { $0.entries.map { $0.card.name } }, anchor: anchor, screen: screen)
        self.anchor = anchor
        self.bridge = layout.bridge
        let panel = NSPanel(contentRect: layout.frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.title = "收一收 · 隐藏图标"
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        panel.level = .init(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let content = PeekHostingView(rootView: PeekView(app: app, groups: sections, layout: layout))
        content.sizingOptions = []
        panel.contentView = content
        panel.setFrame(layout.frame, display: true)
        self.window = panel
        panel.orderFrontRegardless()
    }

    func dismiss(waitForExit: Bool = true) {
        gate.reset(waitForExit: waitForExit)
        window?.orderOut(nil)
        window?.contentView = nil
        window = nil
    }
}

/// A non-activating panel should perform the chosen action on the first click.
private final class PeekHostingView: NSHostingView<PeekView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

struct PeekView: View {
    let app: MenuFold
    let groups: [PeekGroup]
    let layout: PeekLayout
    @State var focused: String?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if layout.contentHeight > layout.size.height {
                ScrollView(.vertical) { contents }
            } else { contents }
        }
        .frame(width: layout.size.width, height: layout.size.height)
        .background {
            LinearGradient(colors: [Color(red: 0.107, green: 0.151, blue: 0.242),
                                    Color(red: 0.064, green: 0.088, blue: 0.153)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .foregroundStyle(.white)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.22), lineWidth: 0.8))
    }

    @ViewBuilder private var contents: some View {
        VStack(spacing: 0) {
            if groups.isEmpty {
                heading(title: "已隐藏", symbol: "eye.slash", count: 0, manage: true)
                Text("点「管理」选择要隐藏的图标。").font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.74)).frame(height: 30)
            } else {
                ForEach(Array(groups.enumerated()), id: \.element.id) { index, section in
                    let first = index == 0
                    let plan = layout.sections[index]
                    let widths = plan.columns
                    if !first { Rectangle().fill(.white.opacity(0.15)).frame(height: 1).frame(height: PeekLayout.dividerHeight) }
                    heading(title: section.label, symbol: section.isHidden ? "eye.slash" : "menubar.rectangle",
                            count: section.entries.count, manage: first)
                    LazyVGrid(columns: widths.map { GridItem(.fixed($0), spacing: 0) }, spacing: 0) {
                        ForEach(Array(section.entries.enumerated()), id: \.element.id) { offset, entry in
                            tile(entry, width: widths[offset % widths.count],
                                 height: plan.rowHeights[offset / widths.count])
                        }
                    }.padding(.top, PeekLayout.headerGap)
                }
            }
        }
        .frame(width: layout.size.width - 2 * PeekLayout.outerInset)
        .padding(PeekLayout.outerInset)
    }

    private func heading(title: String, symbol: String, count: Int, manage: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.75))
            Text(title).font(.system(size: 12, weight: .semibold))
            Text("\(count)").font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.74))
            Spacer()
            if manage {
                Button {
                    app.peek.dismiss()
                    if groups.first?.isHidden == true { app.showHidden() } else { app.showCurrent() }
                } label: {
                    HStack(spacing: 3) {
                        Text("管理")
                        Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                    }.font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white.opacity(0.86))
                        .padding(.horizontal, 8).frame(height: 22)
                        .background(.white.opacity(0.095), in: Capsule())
                }.buttonStyle(.plain).accessibilityLabel("管理菜单栏图标")
            }
        }.padding(.leading, 6).padding(.trailing, 2).frame(height: PeekLayout.headerHeight)
    }

    @ViewBuilder private func symbol(_ entry: PeekEntry, width: CGFloat) -> some View {
        if let image = entry.preview {
            // The menu windows are captured at 2×. Display them at their
            // native size on Retina screens instead of stretching the bitmap.
            let pixels = image.representations.first
            let w = CGFloat(pixels?.pixelsWide ?? Int(image.size.width)) / 2
            let h = CGFloat(pixels?.pixelsHigh ?? Int(image.size.height)) / 2
            let ratio = min(1, (width - 12) / max(1, w), 34 / max(1, h))
            Image(nsImage: image).resizable().interpolation(.high)
                .scaledToFit().frame(width: w * ratio, height: h * ratio)
        } else {
            Image(nsImage: entry.card.icon).resizable().interpolation(.high)
                .scaledToFit().frame(width: 32, height: 32)
        }
    }

    private func tile(_ entry: PeekEntry, width: CGFloat, height: CGFloat) -> some View {
        let title = entry.card.name
        let active = focused == entry.id
        let action = app.ax && entry.card.app != nil ? "打开菜单或 App" : "打开 App"
        return Button { app.usePeekEntry(entry) } label: {
            VStack(spacing: 0) {
                symbol(entry, width: width)
                    .frame(width: width - 12, height: 34)
                Text(verbatim: title).font(Font(PeekLayout.font))
                    .lineLimit(height > PeekLayout.tileHeight ? 2 : 1)
                    .multilineTextAlignment(.center)
                    .frame(width: PeekLayout.labelWidth(in: width),
                           height: 16 + height - PeekLayout.tileHeight, alignment: .top)
                    .foregroundStyle(.white.opacity(active ? 1 : 0.83))
            }
            .padding(.bottom, 4)
            .frame(width: width, height: height)
            .background {
                let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
                shape.fill(LinearGradient(colors: [.white.opacity(0.155), .white.opacity(0.105)],
                                          startPoint: .top, endPoint: .bottom))
                    .overlay(shape.strokeBorder(.white.opacity(0.14), lineWidth: 0.5))
                    .padding(PeekLayout.gap / 2)
                    .opacity(active ? 1 : 0)
            }
            .contentShape(Rectangle())
            .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: active)
        }
        .buttonStyle(.plain)
        .frame(width: width, height: height)
        .accessibilityLabel("\(title) · \(action)")
        .help("\(title) · \(action)\n右键管理图标" + (entry.date.flatMap { entry.preview == nil ? nil : "\n快照 · " + $0.formatted(date: .abbreviated, time: .shortened) } ?? ""))
        .onHover { inside in
            if inside { focused = entry.id }
            else if focused == entry.id { focused = nil }
        }
        .contextMenu {
            Button("打开 \(title)") { app.usePeekEntry(entry, appOnly: true) }
            if entry.card.rule?.canEdit == true {
                Button(entry.card.hidden ? "恢复到菜单栏" : "隐藏此图标") {
                    app.peek.dismiss()
                    app.change(entry.card)
                }
            }
            Divider()
            Button("管理菜单栏图标…") { app.peek.dismiss(); app.showCurrent() }
        }
    }
}
