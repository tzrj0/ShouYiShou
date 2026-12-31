import AppKit
import CoreGraphics

// Native sRGB artwork in 1024-point design coordinates, with optical corrections
// at the two smallest sizes. All geometry is specified with y pointing down.
private let rgb = CGColorSpace(name: CGColorSpace.sRGB)!

private func color(_ value: Int, _ opacity: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: rgb, components: [
        CGFloat(value >> 16 & 255) / 255, CGFloat(value >> 8 & 255) / 255,
        CGFloat(value & 255) / 255, opacity
    ])!
}

private func tile() -> CGPath {
    // Four continuous corners, inset 100 px from the full canvas.
    let path = CGMutablePath()
    path.move(to: CGPoint(x: 512, y: 100))
    for i in 0..<4 {
        let t = CGAffineTransform(translationX: 512, y: 512)
            .rotated(by: CGFloat(i) * .pi / 2).translatedBy(x: -512, y: -512)
        path.addLine(to: CGPoint(x: 633, y: 100), transform: t)
        path.addCurve(to: CGPoint(x: 844, y: 143), control1: CGPoint(x: 749, y: 100),
                      control2: CGPoint(x: 798, y: 110), transform: t)
        path.addCurve(to: CGPoint(x: 881, y: 180), control1: CGPoint(x: 858, y: 153),
                      control2: CGPoint(x: 871, y: 166), transform: t)
        path.addCurve(to: CGPoint(x: 924, y: 391), control1: CGPoint(x: 914, y: 226),
                      control2: CGPoint(x: 924, y: 275), transform: t)
    }
    path.closeSubpath()
    return path
}

private func render(_ side: Int) -> CGImage {
    let factor = CGFloat(side) / 1024
    let small = side <= 32
    let c = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                      space: rgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: factor, y: -factor)
    c.translateBy(x: 0, y: -1024)
    func isolated(_ draw: () -> Void) {
        c.saveGState()
        draw()
        c.restoreGState()
    }
    func fill(_ shape: CGPath, _ paint: CGColor) {
        c.addPath(shape)
        c.setFillColor(paint)
        c.fillPath()
    }
    func shadow(_ shape: CGPath, _ paint: CGColor, _ y: CGFloat, _ blur: CGFloat) {
        isolated {
            c.setShadow(offset: CGSize(width: 0, height: -y * factor),
                        blur: blur * factor, color: paint)
            fill(shape, color(0x202994))
        }
    }
    func clip(_ shape: CGPath, _ draw: () -> Void) {
        isolated { c.addPath(shape); c.clip(); draw() }
    }
    func ramp(_ colors: [(CGFloat,CGColor)]) -> CGGradient {
        CGGradient(colorsSpace: rgb, colors: colors.map { $0.1 } as CFArray,
                   locations: colors.map { $0.0 })!
    }
    func linear(_ a: CGPoint, _ b: CGPoint, _ colors: [(CGFloat,CGColor)]) {
        c.drawLinearGradient(ramp(colors), start: a, end: b,
                             options: [.drawsBeforeStartLocation,.drawsAfterEndLocation])
    }
    func glow(x: CGFloat, y: CGFloat, radius: CGFloat, shade: Int, alpha: CGFloat) {
        let center = CGPoint(x: x, y: y)
        c.drawRadialGradient(ramp([(0, color(shade,alpha)), (1, color(shade,0))]),
                             startCenter: center, startRadius: 0,
                             endCenter: center, endRadius: radius, options: [])
    }
    let base = tile()
    shadow(base, color(0x030728, 0.32), 14, 28)
    clip(base) {
        linear(CGPoint(x: 375, y: 100), CGPoint(x: 605, y: 924), [
            (0, color(0x497FFF)), (0.48, color(0x254FE5)),
            (0.83, color(0x272ABB)), (1, color(0x271B9B))
        ])
        glow(x: 180, y: 86, radius: 670, shade: 0x4BE0FF, alpha: 0.68)
        glow(x: 861, y: 880, radius: 470, shade: 0x8561FF, alpha: 0.56)
        glow(x: 454, y: 572, radius: 405, shade: 0x111B83, alpha: 0.32)
        if !small {
            let rim = base.copy(strokingWithWidth: 12, lineCap: .round, lineJoin: .round,
                                miterLimit: 1)
            clip(rim) {
                linear(CGPoint(x: 512, y: 100), CGPoint(x: 512, y: 924), [
                    (0, color(0xFFFFFF,0.65)), (0.12, color(0xCFEDFF,0.28)),
                    (0.65, color(0xA3C7FF,0.09)), (1, color(0x11185F,0.37))
                ])
            }
        }
    }

    let body = CGRect(x: small ? 164 : 185, y: small ? 352 : 370,
                      width: small ? 696 : 654, height: small ? 320 : 284)
    let bar = CGPath(roundedRect: body, cornerWidth: body.height/2,
                     cornerHeight: body.height/2, transform: nil)
    shadow(bar, color(0x070E78, 0.53), 32, 64)
    shadow(bar, color(0x0D136E, 0.45), 8, 17)
    clip(bar) {
        linear(CGPoint(x: 512, y: body.minY), CGPoint(x: 512, y: body.maxY), [
            (0, color(0xFFFFFF)), (0.42, color(0xFBFEFF)), (0.90, color(0xDBE9FF)),
            (0.97, color(0xCBDBFF)), (1, color(0x95AFFF))
        ])
        glow(x: 237, y: 520, radius: 265, shade: 0xD0F9FF, alpha: 0.55)
        let rim = bar.copy(strokingWithWidth: 9, lineCap: .round, lineJoin: .round, miterLimit: 1)
        clip(rim) {
            linear(CGPoint(x: 512, y: body.minY), CGPoint(x: 512, y: body.maxY),
                   [(0, color(0xFFFFFF,1)), (1, color(0xFFFFFF,0.21))])
        }
    }
    let face = CGMutablePath()
    let dots: [(CGFloat,CGFloat)] = small ? [(273,41),(395,44),(516,46)] :
                                            [(282,29),(384,35),(493,41)]
    for (x,r) in dots {
        face.addEllipse(in: CGRect(x: x-r, y: 512-r, width: 2*r, height: 2*r))
    }
    if !small {
        let line = CGPath(roundedRect: CGRect(x: 584, y: 424, width: 14, height: 176),
                          cornerWidth: 7, cornerHeight: 7, transform: nil)
        fill(line, color(0x7D93D2,0.54))
    }
    let arrow = CGMutablePath()
    arrow.move(to: CGPoint(x: 677, y: 441))
    arrow.addLine(to: CGPoint(x: 748, y: 512))
    arrow.addLine(to: CGPoint(x: 677, y: 583))
    face.addPath(arrow.copy(strokingWithWidth: small ? 60 : 47, lineCap: .round,
                            lineJoin: .round, miterLimit: 1))
    isolated {
        c.translateBy(x: 0, y: 4)
        fill(face, color(0xFFFFFF,0.83))
    }
    clip(face) {
        linear(CGPoint(x: 260, y: 512), CGPoint(x: 751, y: 512),
               [(0, color(0x5196F6)), (0.53, color(0x2959E4)), (1, color(0x2B34C0))])
        if !small {
            let inverse = CGMutablePath()
            inverse.addRect(body.insetBy(dx: -32, dy: -32))
            inverse.addPath(face.normalized(using: .winding))
            c.setShadow(offset: CGSize(width: 0, height: -3*factor),
                        blur: 7*factor, color: color(0x091966, 0.42))
            c.addPath(inverse)
            c.setFillColor(color(0x000000))
            c.fillPath(using: .evenOdd)
        }
    }
    return c.makeImage()!
}

for size in [16, 32, 128, 256, 512] {
    for scale in [1,2] {
        let suffix = scale == 1 ? "" : "@2x"
        let path = "AppIcon.iconset/icon_\(size)x\(size)\(suffix).png"
        let bitmap = NSBitmapImageRep(cgImage: render(size * scale))
        bitmap.size = NSSize(width: size, height: size)
        try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    }
}
