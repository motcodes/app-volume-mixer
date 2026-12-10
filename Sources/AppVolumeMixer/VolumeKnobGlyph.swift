import AppKit

/// A machined hi-fi volume knob ringed by level ticks.
/// One geometry serves the menu bar template image and the colored app icon (`Scripts/make-icon.sh`).
enum VolumeKnobGlyph {
    enum Style {
        /// Monochrome template. Ticks up to `level` (0...1) are solid, the rest faint; the indicator points at `level`.
        case template(level: Float, muted: Bool)
        /// Full-color app icon artwork on a graphite tile.
        case color
    }

    /// Menu bar image, 18 × 18 pt, re-tinted by the system.
    static func menuBarImage(level: Float, muted: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            draw(in: rect, style: .template(level: level, muted: muted))
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "App Volume Mixer"
        return image
    }

    // MARK: Geometry

    /// Sweep runs clockwise from 7 o'clock to 5 o'clock (300°). Angles are math degrees (y up).
    private static let sweepStart: CGFloat = 210 // clockwise from 12 o'clock
    private static let sweepSpan: CGFloat = 300

    private static func radians(forFraction f: CGFloat) -> CGFloat {
        (90 - (sweepStart + sweepSpan * f)) * .pi / 180
    }

    private static func point(_ c: CGPoint, _ r: CGFloat, _ a: CGFloat) -> CGPoint {
        CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
    }

    static func draw(in rect: CGRect, style: Style) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let s = min(rect.width, rect.height)
        let box = CGRect(x: rect.midX - s / 2, y: rect.midY - s / 2, width: s, height: s)
        ctx.saveGState()
        defer { ctx.restoreGState() }
        switch style {
        case let .template(level, muted): drawTemplate(ctx, box, level: CGFloat(min(max(level, 0), 1)), muted: muted)
        case .color: drawColor(ctx, box)
        }
    }

    // MARK: Template

    private static func drawTemplate(_ ctx: CGContext, _ box: CGRect, level: CGFloat, muted: Bool) {
        let s = box.width
        let c = CGPoint(x: box.midX, y: box.midY)
        let black = CGColor(gray: 0, alpha: 1)
        let dim = CGColor(gray: 0, alpha: 0.28)
        ctx.setLineCap(.round)

        // Tick ring: 11 ticks.
        let n = 11
        let lineW = s * 0.07
        for i in 0..<n {
            let f = CGFloat(i) / CGFloat(n - 1)
            let lit = !muted && level > 0 && f <= level + 0.001
            let a = radians(forFraction: f)
            ctx.setStrokeColor(lit ? black : dim)
            ctx.setLineWidth(lineW)
            ctx.move(to: point(c, s * 0.395, a))
            ctx.addLine(to: point(c, s * 0.455, a))
            ctx.strokePath()
        }

        // Knob: ring plus a solid indicator; the face stays open so it reads at 18 px.
        // Muted keeps the knob at minimum with every tick dim.
        let kr = s * 0.29
        let a = radians(forFraction: muted ? 0 : level)
        ctx.setStrokeColor(black)
        ctx.setLineWidth(s * 0.07)
        ctx.strokeEllipse(in: CGRect(x: c.x - kr, y: c.y - kr, width: 2 * kr, height: 2 * kr))
        ctx.setLineWidth(s * 0.09)
        ctx.move(to: point(c, s * 0.09, a))
        ctx.addLine(to: point(c, kr - s * 0.03, a))
        ctx.strokePath()
    }

    // MARK: Color

    /// Superellipse approximating the macOS continuous-corner squircle.
    private static func squircle(_ r: CGRect) -> CGPath {
        let path = CGMutablePath()
        let n: CGFloat = 5
        let steps = 240
        for i in 0...steps {
            let t = CGFloat(i) / CGFloat(steps) * 2 * .pi
            let ct = cos(t), st = sin(t)
            let x = r.midX + r.width / 2 * (ct < 0 ? -1 : 1) * pow(abs(ct), 2 / n)
            let y = r.midY + r.height / 2 * (st < 0 ? -1 : 1) * pow(abs(st), 2 / n)
            if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
        }
        path.closeSubpath()
        return path
    }

    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    private static func drawColor(_ ctx: CGContext, _ box: CGRect) {
        let s = box.width
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let tileRect = box.insetBy(dx: s * 100 / 1024, dy: s * 100 / 1024)
        let t = tileRect.width
        let c = CGPoint(x: tileRect.midX, y: tileRect.midY)
        let tile = squircle(tileRect)

        // Tile drop shadow (outside the grid margin, as system icons do).
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.010), blur: s * 0.022, color: rgb(0, 0, 0, 0.45))
        ctx.addPath(tile); ctx.setFillColor(rgb(0.1, 0.1, 0.11)); ctx.fillPath()
        ctx.restoreGState()

        // Graphite background.
        ctx.saveGState()
        ctx.addPath(tile); ctx.clip()
        let bg = CGGradient(colorsSpace: space, colors: [rgb(0.215, 0.22, 0.235), rgb(0.075, 0.078, 0.088)] as CFArray,
                            locations: [0, 1])!
        ctx.drawLinearGradient(bg, start: CGPoint(x: c.x, y: tileRect.maxY), end: CGPoint(x: c.x, y: tileRect.minY), options: [])
        let vig = CGGradient(colorsSpace: space, colors: [rgb(1, 1, 1, 0.07), rgb(1, 1, 1, 0)] as CFArray, locations: [0, 1])!
        ctx.drawRadialGradient(vig, startCenter: CGPoint(x: c.x, y: tileRect.maxY - t * 0.05), startRadius: 0,
                               endCenter: CGPoint(x: c.x, y: tileRect.maxY - t * 0.05), endRadius: t * 0.8, options: [])
        ctx.restoreGState()
        // Tile rim light.
        ctx.saveGState()
        ctx.addPath(tile); ctx.clip()
        ctx.addPath(tile); ctx.setLineWidth(s * 0.004 * 2); ctx.setStrokeColor(rgb(1, 1, 1, 0.16)); ctx.strokePath()
        ctx.restoreGState()

        let amber = rgb(1.0, 0.62, 0.12)
        let amberHot = rgb(1.0, 0.78, 0.35)
        let amberDim = rgb(1.0, 0.62, 0.12, 0.26)

        // Tick ring: 27 ticks, lit to 70%.
        let level: CGFloat = 0.7
        let n = 27
        let tickIn = t * 0.375, tickOut = t * 0.440
        let big = s >= 200
        for i in 0..<n {
            let f = CGFloat(i) / CGFloat(n - 1)
            let lit = f <= level + 0.001
            let major = i % 13 == 0 || i == n - 1 || i == 6 // ends and a few markers
            _ = major
            let a = radians(forFraction: f)
            let w = (i % 2 == 0 ? t * 0.0125 : t * 0.0095) * (big ? 1 : 1.6)
            let r1 = i % 2 == 0 ? tickIn - t * 0.012 : tickIn
            if lit {
                ctx.saveGState()
                ctx.setShadow(offset: .zero, blur: t * 0.03, color: rgb(1, 0.55, 0.05, 0.9))
                ctx.setStrokeColor(amber)
                ctx.setLineWidth(w); ctx.setLineCap(.round)
                ctx.move(to: point(c, r1, a)); ctx.addLine(to: point(c, tickOut, a)); ctx.strokePath()
                ctx.restoreGState()
                ctx.setStrokeColor(amberHot); ctx.setLineWidth(w * 0.4); ctx.setLineCap(.round)
                ctx.move(to: point(c, r1 + t * 0.01, a)); ctx.addLine(to: point(c, tickOut - t * 0.008, a)); ctx.strokePath()
            } else {
                ctx.setStrokeColor(amberDim); ctx.setLineWidth(w); ctx.setLineCap(.round)
                ctx.move(to: point(c, r1, a)); ctx.addLine(to: point(c, tickOut, a)); ctx.strokePath()
            }
        }

        // Knob.
        let kr = t * 0.325
        let knobRect = CGRect(x: c.x - kr, y: c.y - kr, width: 2 * kr, height: 2 * kr)
        // Soft drop shadow, cast down and slightly right.
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: t * 0.006, height: -t * 0.03), blur: t * 0.06, color: rgb(0, 0, 0, 0.8))
        ctx.setFillColor(rgb(0.05, 0.05, 0.06)); ctx.fillEllipse(in: knobRect)
        ctx.restoreGState()

        // Metal brightness as a function of angle: two broad highlights, dark in between.
        func metal(_ a: CGFloat) -> CGFloat {
            let h1 = pow(max(0, cos(a - 0.9)), 6)          // upper right glint
            let h2 = pow(max(0, cos(a - 0.9 - .pi)), 6)    // opposite glint
            return 0.12 + 0.80 * h1 + 0.62 * h2 + 0.10 * cos(a * 2 + 0.5)
        }
        func drawConic(_ center: CGPoint, _ radius: CGFloat, _ gain: CGFloat, _ tint: (CGFloat, CGFloat, CGFloat)) {
            let slices = 720
            ctx.saveGState()
            ctx.setShouldAntialias(true)
            for i in 0..<slices {
                let a0 = CGFloat(i) / CGFloat(slices) * 2 * .pi
                let a1 = (CGFloat(i) + 1.2) / CGFloat(slices) * 2 * .pi
                let v = min(1, metal((a0 + a1) / 2) * gain)
                ctx.setFillColor(rgb(v * tint.0, v * tint.1, v * tint.2))
                ctx.move(to: center)
                ctx.addArc(center: center, radius: radius, startAngle: a0, endAngle: a1, clockwise: false)
                ctx.closePath(); ctx.fillPath()
            }
            ctx.restoreGState()
        }

        // Outer skirt: knurled rim.
        ctx.saveGState()
        ctx.addEllipse(in: knobRect); ctx.clip()
        drawConic(c, kr, 0.75, (1, 1.0, 1.04))
        if s >= 120 {
            let teeth = 120
            for i in 0..<teeth {
                let a = CGFloat(i) / CGFloat(teeth) * 2 * .pi
                ctx.setLineWidth(max(0.5, t * 0.0032))
                ctx.setStrokeColor(rgb(0, 0, 0, 0.55))
                ctx.move(to: point(c, kr * 0.90, a)); ctx.addLine(to: point(c, kr, a)); ctx.strokePath()
                let a2 = a + .pi / CGFloat(teeth)
                ctx.setStrokeColor(rgb(1, 1, 1, 0.22))
                ctx.move(to: point(c, kr * 0.90, a2)); ctx.addLine(to: point(c, kr, a2)); ctx.strokePath()
            }
        } else {
            // Too small for individual teeth: a darker band suggests the rim.
            ctx.setStrokeColor(rgb(0, 0, 0, 0.35)); ctx.setLineWidth(t * 0.03)
            ctx.strokeEllipse(in: knobRect.insetBy(dx: t * 0.015, dy: t * 0.015))
        }
        // Edge bevel.
        ctx.setLineWidth(t * 0.008)
        ctx.setStrokeColor(rgb(1, 1, 1, 0.45))
        ctx.strokeEllipse(in: knobRect.insetBy(dx: t * 0.004, dy: t * 0.004))
        ctx.restoreGState()

        // Gap between rim and cap.
        let capR = kr * 0.835
        let capRect = CGRect(x: c.x - capR, y: c.y - capR, width: 2 * capR, height: 2 * capR)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -t * 0.006), blur: t * 0.014, color: rgb(0, 0, 0, 0.8))
        ctx.setFillColor(rgb(0.04, 0.04, 0.045)); ctx.fillEllipse(in: capRect.insetBy(dx: -t * 0.004, dy: -t * 0.004))
        ctx.restoreGState()

        // Cap: conic brushed metal with fine circular grain.
        ctx.saveGState()
        ctx.addEllipse(in: capRect); ctx.clip()
        drawConic(c, capR, 1.0, (1, 1.01, 1.05))
        if s >= 120 {
            var seed: UInt64 = 0x9E3779B97F4A7C15
            func rnd() -> CGFloat {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                return CGFloat((seed >> 33) & 0xFFFF) / 65535
            }
            let rings = Int(capR / (t * 0.0022))
            for i in 1..<rings {
                let r = capR * CGFloat(i) / CGFloat(rings)
                let v = rnd()
                ctx.setLineWidth(t * 0.0016)
                ctx.setStrokeColor(v > 0.5 ? rgb(1, 1, 1, (v - 0.5) * 0.16) : rgb(0, 0, 0, (0.5 - v) * 0.22))
                ctx.strokeEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            }
        }
        // Soft top-left sheen and bottom shade for a gently domed face.
        let sheen = CGGradient(colorsSpace: space, colors: [rgb(1, 1, 1, 0.22), rgb(1, 1, 1, 0)] as CFArray, locations: [0, 1])!
        ctx.drawRadialGradient(sheen, startCenter: CGPoint(x: c.x - capR * 0.35, y: c.y + capR * 0.45), startRadius: 0,
                               endCenter: CGPoint(x: c.x - capR * 0.35, y: c.y + capR * 0.45), endRadius: capR * 1.0, options: [])
        let shade = CGGradient(colorsSpace: space, colors: [rgb(0, 0, 0, 0), rgb(0, 0, 0, 0.30)] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(shade, start: CGPoint(x: c.x, y: c.y), end: CGPoint(x: c.x, y: c.y - capR), options: [])
        ctx.restoreGState()
        // Cap edge chamfer.
        ctx.setLineWidth(t * 0.006)
        ctx.setStrokeColor(rgb(1, 1, 1, 0.5))
        ctx.strokeEllipse(in: capRect.insetBy(dx: t * 0.003, dy: t * 0.003))
        ctx.setLineWidth(t * 0.004)
        ctx.setStrokeColor(rgb(0, 0, 0, 0.45))
        ctx.strokeEllipse(in: capRect.insetBy(dx: t * 0.008, dy: t * 0.008))

        // Indicator: glowing amber line near the cap edge, pointing at 70%.
        let a = radians(forFraction: level)
        let ind0 = point(c, capR * 0.52, a), ind1 = point(c, capR * 0.86, a)
        ctx.saveGState()
        ctx.setLineCap(.round)
        // Recessed groove.
        ctx.setStrokeColor(rgb(0, 0, 0, 0.6)); ctx.setLineWidth(t * 0.034)
        ctx.move(to: ind0); ctx.addLine(to: ind1); ctx.strokePath()
        ctx.setShadow(offset: .zero, blur: t * 0.035, color: rgb(1, 0.55, 0.05, 0.95))
        ctx.setStrokeColor(amber); ctx.setLineWidth(t * 0.024)
        ctx.move(to: ind0); ctx.addLine(to: ind1); ctx.strokePath()
        ctx.restoreGState()
        ctx.setStrokeColor(amberHot); ctx.setLineWidth(t * 0.009); ctx.setLineCap(.round)
        ctx.move(to: ind0); ctx.addLine(to: ind1); ctx.strokePath()
    }
}
