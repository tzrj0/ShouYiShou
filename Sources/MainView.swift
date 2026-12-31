import SwiftUI
import ServiceManagement

struct MainView: View {
    @ObservedObject var app: MenuFold
    @FocusState private var searchFocused: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(spacing: 0) {
            titleBar
            Shelf(app: app).padding(.horizontal, 20)
            tools.padding(.vertical, 14).padding(.horizontal, 21)
            if let message = app.problem {
                HStack {
                    Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
                    Text(message).font(.system(size: 12))
                    Spacer()
                    Button("系统设置", action: app.openSystemSettings)
                }.padding(.horizontal, 22).padding(.bottom, 10)
            }
            listing
            footer
        }
        .background(scheme == .dark ? Color(red: 0.122, green: 0.127, blue: 0.147) : Color(red: 0.959, green: 0.966, blue: 0.98))
        .background {
            Button("") { searchFocused = true }
                .keyboardShortcut("f", modifiers: .command).frame(width: 0, height: 0).opacity(0)
            Button("") { if searchFocused { app.query = ""; searchFocused = false } else { app.closePanel() } }
                .keyboardShortcut(.cancelAction).frame(width: 0, height: 0).opacity(0)
        }
        .onAppear { searchFocused = false }
    }

    private var titleBar: some View {
        ZStack {
            Text("收一收").font(.system(size: 13, weight: .semibold))
            HStack(spacing: 10) {
                Spacer()
                if app.scanning { ProgressView().controlSize(.small).scaleEffect(0.75) }
                Button(action: app.reload) {
                    Image(systemName: "arrow.clockwise").frame(width: 24, height: 26).contentShape(Rectangle())
                }.help("刷新图标  ⌘R").accessibilityLabel("刷新图标")
                Button { app.showSettings.toggle() } label: {
                    Image(systemName: "gearshape").frame(width: 24, height: 26).contentShape(Rectangle())
                }
                .popover(isPresented: $app.showSettings, arrowEdge: .bottom) { Preferences(app: app) }
                .help("设置与用法").accessibilityLabel("设置与用法")
            }
            .buttonStyle(.plain).font(.system(size: 14, weight: .medium))
            .foregroundStyle(.secondary).padding(.trailing, 22)
        }.frame(height: 45)
    }

    private var tools: some View {
        HStack(spacing: 12) {
            HStack(spacing: 3) {
                ForEach(Filter.allCases) { tab in
                    let selected = app.filter == tab && app.query.isEmpty
                    Button {
                        app.query = ""
                        app.filter = tab
                        searchFocused = false
                    } label: {
                        HStack(spacing: 6) {
                            Text(tab.rawValue).fontWeight(selected ? .semibold : .medium)
                            Text(String(app.selection(tab).count)).font(.system(size: 12, weight: .medium, design: .rounded))
                                .opacity(0.8).monospacedDigit()
                        }
                        .font(.system(size: 13))
                        .foregroundStyle(selected ? Color.primary : Color.secondary)
                        .padding(.horizontal, 12).frame(height: 27)
                        .background {
                            if selected {
                                Capsule().fill(scheme == .dark ? Color.white.opacity(0.14) : .white)
                                    .shadow(color: .black.opacity(0.09), radius: 1.5, y: 0.8)
                            }
                        }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(3).background(Color.primary.opacity(0.055), in: Capsule())
            Spacer(minLength: 5)
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜索所有 App", text: $app.query).textFieldStyle(.plain)
                    .focused($searchFocused)
                if !app.query.isEmpty {
                    Button { app.query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }.buttonStyle(.plain).accessibilityLabel("清除搜索")
                }
            }
            .font(.system(size: 13)).padding(.horizontal, 11)
            .frame(width: 199, height: 32)
            .background(Color.primary.opacity(0.052), in: Capsule())
            .overlay(Capsule().strokeBorder(searchFocused ? Color.accentColor.opacity(0.8) : Color.primary.opacity(0.025), lineWidth: 1.2))
        }
    }

    @ViewBuilder var listing: some View {
        if app.filtered.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: !app.query.isEmpty ? "magnifyingglass" : app.filter == .hidden ? "eye" : "menubar.rectangle")
                    .font(.system(size: 32, weight: .regular)).foregroundStyle(.secondary)
                Text(!app.query.isEmpty ? "没有找到匹配的 App" : app.filter == .hidden ? "还没有隐藏任何图标" : "没有找到菜单栏图标")
                    .font(.system(size: 16, weight: .semibold))
                Text(!app.query.isEmpty ? "试试应用名称或标识符。" : app.filter == .hidden ? "在「当前」点一下眼睛，就能在这里找到它。" : "可以在「全部 App」里管理系统记录过的应用。")
                    .font(.system(size: 13)).foregroundStyle(.secondary)
                if app.query.isEmpty && app.filter != .all { Button(app.filter == .hidden ? "查看当前图标" : "查看全部 App") { app.filter = app.filter == .hidden ? .current : .all }.padding(.top, 6) }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 196, maximum: 310), spacing: 10)], spacing: 10) {
                    ForEach(app.filtered) { card in
                        CardView(app: app, card: card)
                    }
                }.padding(.horizontal, 20).padding(.bottom, 13)
            }
            .id(app.query.isEmpty ? app.filter.rawValue : "search")
            .frame(maxHeight: .infinity)
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            if !app.notice.isEmpty {
                Text(app.notice).foregroundStyle(.secondary).lineLimit(1).help(app.notice)
                if app.undoKey != nil {
                    Button("撤销", action: app.undo).buttonStyle(.link)
                }
            } else {
                Image(systemName: "info.circle").font(.system(size: 12)).foregroundStyle(.secondary)
                Text(app.filter == .all ? "这里只列出 macOS 记录过的 App，开关会同步到系统设置。" :
                    app.filter == .hidden ? "点划线的眼睛恢复显示。退出后系统仍会保留你的选择。" :
                    app.hoverEnabled ? "点眼睛隐藏，悬停在菜单栏的四格按钮上可临时查看。" :
                    "新图标默认显示。点眼睛隐藏，退出后设置仍保留。")
                    .lineLimit(1).foregroundStyle(.secondary)
            }
            Spacer(minLength: 5)
            if !app.managed.isEmpty {
                Button("恢复我隐藏的图标", action: app.restoreManaged)
                    .buttonStyle(.link)
            } else {
                Button("系统菜单栏设置…", action: app.openSystemSettings)
                    .buttonStyle(.link)
            }
        }
        .font(.system(size: 12))
        .padding(.horizontal, 23).frame(height: 45)
        .overlay(alignment: .top) { Divider().padding(.horizontal, 20) }
    }
}

private struct CardView: View {
    @ObservedObject var app: MenuFold
    let card: AppCard
    @Environment(\.colorScheme) var scheme
    private var hover: Bool { app.hoveredID == card.id }
    @State private var eyeHover = false

    private var group: Bool { app.affected(card).count > 1 || (!card.independent && card.rule != nil) || card.symbols.count > 1 }
    private var color: Color {
        if card.hidden { return .secondary }
        if card.overflow { return .orange }
        if card.visible { return Color(red: 0.11, green: 0.68, blue: 0.44) }
        return .secondary.opacity(0.56)
    }
    var body: some View {
        HStack(spacing: 9) {
            Button { app.launch(card.url) } label: {
                if app.preferSymbols, card.useMenuIcon, let original = card.symbols.first?.symbol {
                    Image(nsImage: original).resizable().interpolation(.high).scaledToFit()
                        .frame(width: 35, height: 35)
                        .background(LinearGradient(colors: [Color.indigo, Color.blue], startPoint: .bottomTrailing, endPoint: .topLeading),
                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .frame(width: 43, height: 43)
                } else {
                    Image(nsImage: card.icon).resizable().interpolation(.high).scaledToFit()
                        .frame(width: 43, height: 43).opacity(card.hidden ? 0.72 : 1)
                }
            }.buttonStyle(.plain).help("打开 \(card.name)").accessibilityLabel("打开 \(card.name)")
            VStack(alignment: .leading, spacing: 4) {
                Text(card.name).font(.system(size: 13.5, weight: .semibold))
                    .lineLimit(2).minimumScaleFactor(0.85)
                    .foregroundStyle(card.hidden ? .secondary : .primary)
                    .help("\(card.name) · \(card.id)")
                HStack(spacing: 5) {
                    Circle().fill(color).frame(width: 6, height: 6)
                    Text(card.status).lineLimit(1)
                    if group {
                        Image(systemName: "link").font(.system(size: 10, weight: .semibold))
                            .help("共用系统开关 · " + app.affected(card).map(\.name).joined(separator: "、"))
                    }
                }.font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            let editable = card.rule?.canEdit == true && app.problem == nil
            let action = editable ? (card.hidden ? "重新显示" : "隐藏") + card.name : "前往系统设置"
            Button { app.change(card) } label: {
                Image(systemName: editable ? (card.hidden ? "eye.slash" : "eye") : "arrow.up.right")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(card.hidden || !editable ? Color.secondary : Color.accentColor)
                    .frame(width: 30, height: 30)
                    .background((card.hidden ? Color.secondary : .accentColor).opacity(eyeHover ? 0.19 : 0.08), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain).onHover { eyeHover = $0 }
            .help(action + (group ? "（共用开关）" : "")).accessibilityLabel(action)
        }
        .padding(.horizontal, 11)
        .frame(height: 66)
        .background(scheme == .dark ? Color.white.opacity(card.hidden ? 0.04 : 0.065) : .white.opacity(card.hidden ? 0.66 : 1),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(hover ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.069), lineWidth: hover ? 1.1 : 0.7))
        .onHover { inside in
            if inside { app.hoveredID = card.id }
            else if app.hoveredID == card.id { app.hoveredID = nil }
        }
        .onDisappear { if app.hoveredID == card.id { app.hoveredID = nil } }
        .contextMenu {
            Button("打开 \(card.name)") { app.launch(card.url) }
            if card.rule?.canEdit == true {
                Button(card.hidden ? "重新显示" : "隐藏图标") { app.change(card) }
            }
            Button("系统菜单栏设置…", action: app.openSystemSettings)
        }
    }
}

private struct Preferences: View {
    @ObservedObject var app: MenuFold
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("收一收设置").font(.system(size: 17, weight: .semibold))
            HStack {
                Text("登录时打开")
                Spacer()
                if app.login == .requiresApproval {
                    Button("前往允许", action: SMAppService.openSystemSettingsLoginItems)
                } else {
                    Toggle("登录时打开", isOn: Binding(get: { app.login == .enabled }, set: app.changeLogin))
                        .toggleStyle(.switch).controlSize(.small).labelsHidden()
                }
            }
            HStack {
                Text("优先使用菜单栏原图")
                Spacer()
                Toggle("优先使用菜单栏原图", isOn: $app.preferSymbols)
                    .toggleStyle(.switch).controlSize(.small).labelsHidden()
                    .onChange(of: app.preferSymbols) { _, enabled in if enabled { app.reload() } }
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("悬停显示隐藏图标")
                    Spacer()
                    Toggle("悬停显示隐藏图标", isOn: $app.hoverEnabled).labelsHidden()
                }
                HStack {
                    Text("悬停时也显示放不下的图标")
                    Spacer()
                    Toggle("悬停时也显示放不下的图标", isOn: $app.hoverOverflow).labelsHidden()
                }.disabled(!app.hoverEnabled)
            }.toggleStyle(.switch).controlSize(.small)
            HStack {
                Text("固定栏只补齐放不下的图标")
                Spacer()
                Toggle("固定栏只补齐放不下的图标", isOn: $app.pinOverflow)
                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
            }.help("还没识别位置的新图标也会显示在固定栏。")
            Divider()
            Text("可选权限").fontWeight(.semibold)
            permission("识别位置与打开菜单", app.ax, app.askAccessibility)
            Text("允许「辅助功能」后，可识别放不下的图标，并尝试从悬停弹窗打开原菜单。")
                .font(.system(size: 12)).foregroundStyle(.secondary)
            permission("更新图标快照", app.capture, app.askPhotos)
            Text("「屏幕录制」仅用于提取单个菜单栏图标。角标以快照为准。没有授权时也能用 App 图标和隐藏开关。")
                .font(.system(size: 12)).foregroundStyle(.secondary)
            if let newest = app.index.links.compactMap(\.time).max() {
                HStack {
                    Text("本机快照 · " + newest.formatted(date: .abbreviated, time: .shortened))
                        .font(.system(size: 11.5)).foregroundStyle(.secondary)
                    Spacer()
                    Button("清除快照", action: app.clearImages).controlSize(.small)
                }
            }
            Divider()
            Text("隐藏设置会同步到 macOS，退出后仍然保留。链接符号表示多个图标共用一个开关。")
                .font(.system(size: 12)).foregroundStyle(.secondary)
            HStack {
                Button("系统菜单栏设置…", action: app.openSystemSettings)
                Spacer()
                Button("退出收一收", action: app.quit)
            }
        }
        .lineSpacing(2).font(.system(size: 13))
        .fixedSize(horizontal: false, vertical: true)
        .padding(20).frame(width: 350)
    }

    private func permission(_ label: String, _ enabled: Bool, _ action: @escaping () -> Void) -> some View {
        HStack {
            Text(label)
            Spacer()
            if enabled {
                Label("已允许", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 12)).foregroundStyle(.green)
            } else {
                Button("前往允许", action: action).controlSize(.small)
            }
        }
    }
}
