import SwiftUI

struct ShelfBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(stops: [.init(color: Color(red: 0.085, green: 0.26, blue: 0.65), location: 0),
                                   .init(color: Color(red: 0.16, green: 0.33, blue: 0.79), location: 0.45),
                                   .init(color: Color(red: 0.25, green: 0.17, blue: 0.65), location: 1)],
                           startPoint: .leading, endPoint: .trailing)
            GeometryReader { geo in
                let w = geo.size.width, h = geo.size.height
                Path { p in
                    p.move(to: .init(x: 0, y: h * 0.3))
                    p.addCurve(to: .init(x: w, y: h * 0.62), control1: .init(x: 0.36*w,y: h * 1.5),
                               control2: .init(x: 0.58*w,y: h * -0.72))
                    p.addLine(to: .init(x: w, y: h))
                    p.addLine(to: .init(x: 0, y: h))
                    p.closeSubpath()
                }.fill(LinearGradient(colors: [.cyan.opacity(0.43), .blue.opacity(0.08)], startPoint: .leading, endPoint: .trailing))
                Path { p in
                    p.move(to: .init(x: w * 0.27, y: h))
                    p.addCurve(to: .init(x: w, y: 0), control1: .init(x: w * 0.54, y: h * 0.2),
                               control2: .init(x: w * 0.76, y: h * 1.22))
                    p.addLine(to: .init(x: w, y: h))
                    p.closeSubpath()
                }.fill(LinearGradient(colors: [.indigo.opacity(0.13), .purple.opacity(0.42)], startPoint: .leading, endPoint: .trailing))
            }
        }
    }
}

struct ShelfSymbol: View {
    @ObservedObject var app: MenuFold
    let icon: MenuIcon
    @Binding var hover: String?
    var wide = true

    private var tip: String {
        let action = app.ax && icon.position != nil ? "打开菜单" : "打开 App"
        var label = "\(icon.name) · \(action)"
        if app.preferSymbols, icon.symbol != nil, let date = icon.date {
            label += "\n图标快照 · " + date.formatted(date: .abbreviated, time: .shortened)
        }
        return label
    }
    var body: some View {
        Button { app.activate(icon) } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(.white.opacity(hover == icon.id || app.hoveredID == icon.appID ? 0.21 : 0.001))
                if app.preferSymbols, let img = icon.symbol {
                    Image(nsImage: img).resizable().aspectRatio(contentMode: .fit)
                        .frame(maxWidth: wide ? 55 : 44, maxHeight: 38)
                } else {
                    Image(nsImage: icon.appIcon).resizable().interpolation(.high)
                        .scaledToFit().frame(width: 32, height: 32)
                }
            }.frame(maxWidth: .infinity).frame(height: 38).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(tip)
        .accessibilityLabel(tip)
        .onHover { inside in
            if inside { hover = icon.id; app.hoveredID = icon.appID }
            else if hover == icon.id {
                hover = nil
                if app.hoveredID == icon.appID { app.hoveredID = nil }
            }
        }
        .contextMenu {
            Button("打开 \(icon.name)") { app.launch(icon.app.url) }
            if app.ax && icon.position != nil { Button("打开菜单栏菜单") { app.activate(icon) } }
            if let card = app.cards.first(where: { $0.id == icon.appID }), card.rule?.canEdit == true {
                Divider()
                Button("隐藏菜单栏图标") { app.change(card) }
            }
        }
    }
}

struct Shelf: View {
    @ObservedObject var app: MenuFold
    @State private var hover: String?

    private var symbols: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44, maximum: 60), spacing: 4)], spacing: 5) {
            ForEach(app.strip) { icon in
                ShelfSymbol(app: app, icon: icon, hover: $hover)
            }
        }
    }

    private var summary: String {
        if let hot = app.strip.first(where: { $0.id == hover || $0.appID == app.hoveredID }) {
            return hot.name + (hot.position?.visible == false && app.overflow > 0 ? " · 空间不足" : "")
        }
        let all = app.strip.count
        if app.overflow > 0 { return "\(all) 个图标 · \(app.overflow) 个在菜单栏放不下" }
        if all == 0 { return app.scanning ? "正在识别图标" : "暂无可显示的图标" }
        if app.strip.contains(where: { $0.position == nil }) { return "\(all) 个允许显示的图标" }
        return "\(all) 个图标"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 11) {
                Text("菜单栏全览").font(.system(size: 18, weight: .semibold))
                Text(summary).font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.86)).lineLimit(1)
                Spacer(minLength: 4)
                Button(action: app.togglePin) {
                    Label(app.pinned ? "取消固定" : "固定图标栏",
                          systemImage: app.pinned ? "pin.fill" : "pin")
                        .font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 12).frame(height: 28)
                        .background(.white.opacity(0.17), in: Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(0.2), lineWidth: 0.8))
                }
                .buttonStyle(.plain)
                .help("在屏幕顶部多放一排可以拖动的图标，关闭主窗口后仍然显示。")
            }.padding(.horizontal, 3)
            Group {
                if app.strip.isEmpty {
                    Text(app.hidden.isEmpty ? "暂无可显示的图标" : "在「已隐藏」里点一下眼睛，可以恢复图标。")
                        .font(.system(size: 13)).foregroundStyle(.white.opacity(0.9))
                        .frame(maxWidth: .infinity, minHeight: 38)
                } else {
                    // A second line is preferable to cropping the end of the overview.
                    if app.strip.count <= 12 {
                        HStack(spacing: 3) {
                            ForEach(app.strip) { icon in
                                ShelfSymbol(app: app, icon: icon, hover: $hover).frame(maxWidth: 65)
                            }
                        }.frame(maxWidth: .infinity)
                    } else if app.strip.count <= 36 {
                        symbols
                    } else {
                        ScrollView { symbols }.frame(height: 124)
                    }
                }
            }
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(Color(red: 0.025, green: 0.068, blue: 0.21).opacity(0.44),
                        in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(.white.opacity(0.16), lineWidth: 0.8))
        }
        .padding(15)
        .foregroundStyle(.white)
        .background { ShelfBackground() }
        .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
        .onDisappear { hover = nil; app.hoveredID = nil }
    }
}

struct PinnedView: View {
    @ObservedObject var app: MenuFold
    @State private var hover: String?
    var body: some View {
        HStack(spacing: 6) {
            Button(action: app.showCurrent) {
                Image(systemName: "square.grid.2x2.fill")
                    .font(.system(size: 14, weight: .medium)).frame(width: 30, height: 34)
                    .contentShape(Rectangle())
            }.help("打开收一收")
            Rectangle().fill(.white.opacity(0.26)).frame(width: 1, height: 22)
            if app.pinnedItems.isEmpty {
                Text(app.pinOverflow && !app.strip.isEmpty ? "菜单栏放得下" : "暂无图标")
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.78)).frame(maxWidth: .infinity)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(44), spacing: 2), count: app.pinColumns), spacing: 2) {
                    ForEach(app.pinnedItems) { icon in
                        ShelfSymbol(app: app, icon: icon, hover: $hover, wide: false).frame(width: 44)
                    }
                }.frame(maxWidth: .infinity)
            }
            Button(action: app.toggleOverflow) {
                Image(systemName: app.pinOverflow ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    .font(.system(size: 17, weight: .medium)).frame(width: 24, height: 24).contentShape(Circle())
            }.help(app.pinOverflow ? "固定栏显示所有图标" : "固定栏只补齐放不下的图标")
            Button(action: app.togglePin) {
                Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                    .frame(width: 24, height: 24).background(.white.opacity(0.14), in: Circle())
            }.help("取消固定")
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .buttonStyle(.plain).foregroundStyle(.white)
        .background(Color(red: 0.085, green: 0.12, blue: 0.21).opacity(0.96))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.19), lineWidth: 1))
    }
}
