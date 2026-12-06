import SwiftUI

/// Детерминированный генератор случайных чисел (одинаковая картинка для одного сервера).
struct SplitMix64 {
    var state: UInt64
    init(_ seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    mutating func double() -> Double { Double(next() >> 11) / Double(1 << 53) }
    mutating func int(_ range: ClosedRange<Int>) -> Int { range.lowerBound + Int(next() % UInt64(range.count)) }
}

private func shade(_ c: Color, _ amount: Double) -> Color {
    let ns = NSColor(c).usingColorSpace(.sRGB) ?? .gray
    let f = 1 + amount
    return Color(.sRGB, red: min(1, max(0, ns.redComponent * f)), green: min(1, max(0, ns.greenComponent * f)),
                 blue: min(1, max(0, ns.blueComponent * f)), opacity: 1)
}

// MARK: - Процедурный пиксельный пейзаж (оригинальная графика, без ассетов Mojang)
//
// Плавное небо, звёзды, полосатое ретро-солнце,
// несколько слоёв холмов-силуэтов «ступеньками» с воздушной перспективой.

struct PixelBanner: View {
    let seed: UInt64
    let biome: BannerBiome
    /// Цвет, в который картинка плавно уходит снизу (обычно фон окна).
    var fadeTo: Color? = Theme.content
    /// Положение солнца/луны по горизонтали (0…1); nil — по умолчанию, в просвете между колонками «Обзора».
    var sunX: Double? = nil

    var body: some View {
        Canvas(rendersAsynchronously: true) { ctx, size in
            PixelBanner.draw(ctx: ctx, size: size, seed: seed, biome: biome, fadeTo: fadeTo, sunX: sunX)
        }
        .drawingGroup()
        .clipped()
        .accessibilityHidden(true)
    }

    enum Sun { case none, striped(top: UInt32, bottom: UInt32, y: Double, r: Double), disc(UInt32, y: Double, r: Double), moon(y: Double) }

    struct Scene {
        var sky: [UInt32]
        var sun: Sun
        var stars: Double = 0
        var cloud: (UInt32, Double)?
        var layers: [UInt32]
        var rim: UInt32?
        var trees: UInt32?
        var treeDensity = 0.12
        var spruce = false
        var snowCaps = false
        var cactus = false
        var pillars = false
        var embers = false
        var horizon: Double = 0.6
    }

    static func scene(_ b: BannerBiome) -> Scene {
        switch b {
        case .dusk:
            return Scene(sky: [0x06100B, 0x0C2318, 0x1C4A33, 0x5E8C4E, 0xD9C77A],
                         sun: .striped(top: 0xFFF1A8, bottom: 0xF2B65E, y: 0.52, r: 0.17), stars: 1,
                         cloud: (0x7FB07A, 0.4), layers: [0x3E6E45, 0x2A5233, 0x183823, 0x0B1E12],
                         rim: 0x5CA650, trees: 0x0B1E12, treeDensity: 0.08)
        case .plains:
            return Scene(sky: [0x2C4FA6, 0x4F7FD9, 0x8DB6EE, 0xCFE3F5, 0xF6E2C2],
                         sun: .disc(0xFFF6CF, y: 0.3, r: 0.06), cloud: (0xFFFFFF, 0.75),
                         layers: [0x8FB3C9, 0x6E9F8A, 0x4E8A4A, 0x2F6A2C], rim: 0x7BCB55, trees: 0x2A5A26, treeDensity: 0.12)
        case .forest:
            return Scene(sky: [0x0B1510, 0x22301F, 0x6E5A32, 0xE0824A, 0xFFC27A],
                         sun: .striped(top: 0xFFE29A, bottom: 0xFF8A4C, y: 0.5, r: 0.15), stars: 0.35,
                         cloud: (0xE8A070, 0.4), layers: [0x7A6A42, 0x4E5232, 0x2A3A24, 0x0F1B12],
                         rim: 0x2F5A2E, trees: 0x10180F, treeDensity: 0.3)
        case .snowy:
            return Scene(sky: [0x24345E, 0x4E6DA8, 0x9DBBE0, 0xDCE8F5, 0xF2F6FB],
                         sun: .disc(0xFFFBEA, y: 0.3, r: 0.055), cloud: (0xFFFFFF, 0.6),
                         layers: [0xB9C9E2, 0x96AACB, 0x6E86AE, 0x3E5376], rim: 0xF4F8FC, trees: 0x22392F,
                         treeDensity: 0.22, spruce: true, snowCaps: true)
        case .desert:
            return Scene(sky: [0x24448F, 0x4F7FD0, 0x9EC0E8, 0xF2D6A2, 0xF7B77A],
                         sun: .disc(0xFFF1C2, y: 0.3, r: 0.07),
                         layers: [0xE9C58A, 0xDDAA6A, 0xC98E4E, 0xA9703A], rim: 0xF3D59A, trees: 0x4E8C2E, treeDensity: 0.09, cactus: true)
        case .nether:
            return Scene(sky: [0x120303, 0x2E0707, 0x5C1209, 0x9E2A12, 0xD9551C],
                         sun: .none, layers: [0x6E1E1E, 0x521616, 0x380E0E, 0x200606],
                         rim: 0xA8332A, embers: true, horizon: 0.55)
        case .end:
            return Scene(sky: [0x05030A, 0x0E0820, 0x1E1240, 0x34205E, 0x4C2E78],
                         sun: .none, stars: 1.4, layers: [0x3A3060, 0x2C2550, 0xBDB77E, 0xDCD69A],
                         rim: 0xEDE8B4, pillars: true, horizon: 0.62)
        case .night:
            return Scene(sky: [0x03050D, 0x08102A, 0x14214D, 0x2A3F78, 0x46609A],
                         sun: .moon(y: 0.27), stars: 1.2, cloud: (0x5A6FA8, 0.25),
                         layers: [0x34467A, 0x25335C, 0x182543, 0x0B1224], rim: 0x2F4A7A, trees: 0x0A1020, treeDensity: 0.14)
        }
    }

    static func draw(ctx: GraphicsContext, size: CGSize, seed: UInt64, biome: BannerBiome, fadeTo: Color?, sunX sunPos: Double? = nil) {
        var rng = SplitMix64(seed)
        let sc = scene(biome)
        let W = size.width, H = size.height
        guard W > 4, H > 4 else { return }
        // Размер «пикселя» сцены
        let p = max(3, min(7, (H / 90).rounded()))
        func px(_ v: CGFloat) -> CGFloat { (v / p).rounded() * p }
        func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: Color) {
            ctx.fill(Path(CGRect(x: x, y: y, width: w, height: h)), with: .color(c))
        }
        let horizonY = H * sc.horizon

        // Небо
        let stops = sc.sky.enumerated().map { Gradient.Stop(color: Color(hex: $0.element), location: Double($0.offset) / Double(max(1, sc.sky.count - 1))) }
        ctx.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .linearGradient(Gradient(stops: stops), startPoint: .zero, endPoint: CGPoint(x: 0, y: horizonY + H * 0.12)))

        // Звёзды: точки и «крестики»
        if sc.stars > 0 {
            let count = Int(Double(W * H) / 9000 * sc.stars)
            let sp = max(2, (p * 0.5).rounded())
            for _ in 0..<count {
                let x = (rng.double() * W / sp).rounded() * sp, y = (rng.double() * horizonY * 0.85 / sp).rounded() * sp
                let a = 0.2 + rng.double() * 0.65 * (1 - Double(y / horizonY) * 0.6)
                if rng.double() < 0.05 {
                    rect(x - sp, y, sp * 3, sp, .white.opacity(a * 0.5))
                    rect(x, y - sp, sp, sp * 3, .white.opacity(a * 0.5))
                    rect(x, y, sp, sp, .white.opacity(min(1, a * 1.3)))
                } else {
                    rect(x, y, sp, sp, .white.opacity(a * (rng.double() < 0.3 ? 1 : 0.6)))
                }
            }
        }

        // Солнце / луна
        let sunJitter = rng.double()
        let sunX = W * (sunPos ?? (0.5 + sunJitter * 0.07))
        switch sc.sun {
        case .none: break
        case .striped(let top, let bottom, let yf, let rf):
            let r = px(min(W, H) * rf), cy = H * yf
            ctx.fill(Path(ellipseIn: CGRect(x: sunX - r * 2.4, y: cy - r * 2.4, width: r * 4.8, height: r * 4.8)),
                     with: .radialGradient(Gradient(colors: [Color(hex: top).opacity(0.35), .clear]), center: CGPoint(x: sunX, y: cy), startRadius: r * 0.6, endRadius: r * 2.4))
            var y = -r
            var band = 0
            while y < r {
                let half = px(sqrt(max(0, r * r - (y + p / 2) * (y + p / 2))))
                let t = Double((y + r) / (2 * r))
                // Полосы в нижней половине, как у ретро-заката
                let gap: Bool = {
                    guard t > 0.3 else { return false }
                    let k = Int((t - 0.3) * 10)
                    return band % max(2, 5 - k) == 0
                }()
                if !gap && half > 0 {
                    rect(sunX - half, cy + y, half * 2, p, mix(top, bottom, t))
                }
                y += p
                band += 1
            }
        case .disc(let c, let yf, let rf):
            let r = px(min(W, H) * rf), cy = H * yf
            ctx.fill(Path(ellipseIn: CGRect(x: sunX - r * 3, y: cy - r * 3, width: r * 6, height: r * 6)),
                     with: .radialGradient(Gradient(colors: [Color(hex: c).opacity(0.45), .clear]), center: CGPoint(x: sunX, y: cy), startRadius: r * 0.5, endRadius: r * 3))
            rect(sunX - r, cy - r, r * 2, r * 2, Color(hex: c))
            rect(sunX - r - p, cy - r + p, p, r * 2 - 2 * p, Color(hex: c).opacity(0.6))
            rect(sunX + r, cy - r + p, p, r * 2 - 2 * p, Color(hex: c).opacity(0.6))
        case .moon(let yf):
            let r = px(min(W, H) * 0.045), cy = H * yf
            ctx.fill(Path(ellipseIn: CGRect(x: sunX - r * 3, y: cy - r * 3, width: r * 6, height: r * 6)),
                     with: .radialGradient(Gradient(colors: [Color(hex: 0xC8D4FF).opacity(0.25), .clear]), center: CGPoint(x: sunX, y: cy), startRadius: r * 0.5, endRadius: r * 3))
            rect(sunX - r, cy - r, r * 2, r * 2, Color(hex: 0xE6EBF7))
            for _ in 0..<4 {
                let cx = sunX - r + px(rng.double() * r * 1.5), cyy = cy - r + px(rng.double() * r * 1.5)
                rect(cx, cyy, p * 2, p * 2, Color(hex: 0xBFC7DD))
            }
        }

        // Облака-полосы
        if let (cc, ca) = sc.cloud {
            let n = 3 + Int(W / 320)
            for _ in 0..<n {
                let cy = px(H * (0.12 + rng.double() * (sc.horizon - 0.2)))
                let cx = px(rng.double() * W)
                let rows = 2 + rng.int(0...2)
                var w = px(W * (0.08 + rng.double() * 0.14))
                for r in 0..<rows {
                    let off = px(CGFloat(rng.double() - 0.5) * w * 0.4)
                    rect(cx + off, cy + CGFloat(r) * p, w, p, Color(hex: cc).opacity(ca * (1 - Double(r) * 0.18)))
                    w = px(w * (0.6 + CGFloat(rng.double()) * 0.35))
                }
            }
        }

        // Слои холмов
        let skyEnd = Color(hex: sc.sky.last ?? 0)
        let layerCount = sc.layers.count
        for (i, hex) in sc.layers.enumerated() {
            let depth = Double(i) / Double(max(1, layerCount - 1))         // 0 — дальний, 1 — ближний
            let base = horizonY + H * CGFloat(0.02 + depth * 0.2)
            let amp = H * CGFloat(0.05 + (1 - depth) * 0.07)
            let colW = p * CGFloat(i < 2 ? 3 : 2)
            let f1 = 0.004 + rng.double() * 0.004, f2 = 0.011 + rng.double() * 0.01
            let ph1 = rng.double() * 6.28, ph2 = rng.double() * 6.28
            let color = Color(hex: hex)
            let flat = biome == .end && i >= 2
            var heights: [CGFloat] = []
            var x: CGFloat = 0
            while x < W + colW {
                let n = sin(Double(x) * f1 + ph1) * 0.65 + sin(Double(x) * f2 + ph2) * 0.35
                let top = flat ? base + px(CGFloat(n) * amp * 0.25) : px(base - CGFloat(n) * amp)
                heights.append(top)
                rect(x, top, colW + 0.5, H - top + 1, color)
                x += colW
            }
            // Воздушная дымка на дальних слоях
            if depth < 0.99 {
                let hazeTop = heights.min() ?? base
                ctx.fill(Path(CGRect(x: 0, y: hazeTop, width: W, height: H - hazeTop)),
                         with: .linearGradient(Gradient(colors: [skyEnd.opacity(0.22 * (1 - depth)), .clear]),
                                               startPoint: CGPoint(x: 0, y: hazeTop), endPoint: CGPoint(x: 0, y: hazeTop + H * 0.25)))
            }
            // Кромка (трава/снег/подсветка) на ближних слоях
            if let rim = sc.rim, i >= layerCount - 2 {
                for (k, top) in heights.enumerated() {
                    let rc = Color(hex: rim).opacity(i == layerCount - 1 ? 0.9 : 0.45)
                    rect(CGFloat(k) * colW, top, colW + 0.5, p, rc)
                    if sc.snowCaps && rng.double() < 0.5 { rect(CGFloat(k) * colW, top + p, colW, p, rc.opacity(0.6)) }
                }
            }
            // Снежные шапки на дальних горах
            if sc.snowCaps && i < 2 {
                let peak = heights.min() ?? base
                for (k, top) in heights.enumerated() where top < peak + amp * 0.5 {
                    rect(CGFloat(k) * colW, top, colW + 0.5, p * 2, Color.white.opacity(0.7))
                }
            }
            // Деревья, кактусы, колонны — на двух ближних слоях
            if i >= layerCount - 2 {
                var k = 2
                while k < heights.count - 2 {
                    let gx = CGFloat(k) * colW, top = heights[k]
                    if let t = sc.trees, rng.double() < sc.treeDensity * (i == layerCount - 1 ? 1 : 0.6) {
                        let tc = i == layerCount - 1 ? Color(hex: t) : mix(hex, t, 0.5)
                        let scale: CGFloat = i == layerCount - 1 ? 1 : 0.7
                        if sc.cactus {
                            let hgt = px((p * 4 + CGFloat(rng.int(0...3)) * p) * scale)
                            rect(gx, top - hgt, p * 2, hgt, tc)
                            rect(gx - p * 2, top - hgt * 0.7, p * 2, p, tc)
                            rect(gx - p * 2, top - hgt * 0.7 - p * 2, p, p * 2, tc)
                        } else if sc.spruce {
                            let tiers = 3 + rng.int(0...2)
                            for t2 in 0..<tiers {
                                let w = CGFloat(tiers - t2) * p * 2 * scale
                                rect(gx + p - w / 2, top - CGFloat(t2 + 1) * p * 2 * scale, w, p * 2 * scale + 0.5, tc)
                            }
                            rect(gx, top - p * 2, p * 2, p * 2, tc)
                        } else {
                            let trunk = px((p * 3 + CGFloat(rng.int(0...2)) * p) * scale)
                            rect(gx, top - trunk, p * 2, trunk, tc)
                            let cw = px(p * 7 * scale), ch = px(p * 5 * scale)
                            rect(gx + p - cw / 2, top - trunk - ch + p, cw, ch, tc)
                            rect(gx + p - cw / 2 + p, top - trunk - ch, cw - 2 * p, p, tc)
                        }
                        k += 4
                        continue
                    }
                    if sc.pillars && i == layerCount - 2 && rng.double() < 0.07 {
                        let hgt = px(H * CGFloat(0.12 + rng.double() * 0.16))
                        rect(gx, top - hgt, p * 4, hgt, Color(hex: 0x120C1E))
                        rect(gx + p, top - hgt - p * 2, p * 2, p * 2, Color(hex: 0xE58BFF))
                        ctx.fill(Path(ellipseIn: CGRect(x: gx - p * 4, y: top - hgt - p * 7, width: p * 12, height: p * 12)),
                                 with: .radialGradient(Gradient(colors: [Color(hex: 0xE58BFF).opacity(0.35), .clear]),
                                                       center: CGPoint(x: gx + p * 2, y: top - hgt - p), startRadius: 1, endRadius: p * 6))
                        k += 6
                        continue
                    }
                    k += 1
                }
            }
        }

        // Незер: искры и свечение лавы
        if sc.embers {
            ctx.fill(Path(CGRect(x: 0, y: H * 0.7, width: W, height: H * 0.3)),
                     with: .linearGradient(Gradient(colors: [.clear, Color(hex: 0xFF6A1A).opacity(0.35)]), startPoint: CGPoint(x: 0, y: H * 0.7), endPoint: CGPoint(x: 0, y: H)))
            for _ in 0..<Int(W / 14) {
                let x = px(rng.double() * W), y = px(H * (0.15 + rng.double() * 0.7))
                rect(x, y, p, p, Color(hex: rng.double() < 0.5 ? 0xFFB347 : 0xFF6A2A).opacity(0.5 + rng.double() * 0.5))
            }
        }

        // Плавный уход в фон окна снизу
        if let fadeTo {
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .linearGradient(Gradient(colors: [.clear, fadeTo.opacity(0.55), fadeTo]),
                                           startPoint: CGPoint(x: 0, y: H * 0.55), endPoint: CGPoint(x: 0, y: H)))
        }
    }

    private static func mix(_ a: UInt32, _ b: UInt32, _ t: Double) -> Color {
        func ch(_ v: UInt32, _ s: UInt32) -> Double { Double((v >> s) & 0xFF) / 255 }
        let t = min(1, max(0, t))
        return Color(.sRGB, red: ch(a, 16) * (1 - t) + ch(b, 16) * t,
                     green: ch(a, 8) * (1 - t) + ch(b, 8) * t,
                     blue: ch(a, 0) * (1 - t) + ch(b, 0) * t, opacity: 1)
    }
}

// MARK: - Изометрический блок-иконка ядра

struct CoreBlockIcon: View {
    let core: ServerCore
    var size: CGFloat = 32

    var body: some View {
        IsoBlock(top: colors.top, side: colors.side, topStrip: colors.strip, seed: UInt64(core.rawValue.hashValue & 0xFFFF))
            .frame(width: size, height: size)
    }

    private var colors: (top: Color, side: Color, strip: Color?) {
        switch core {
        case .vanilla: return (Color(hex: 0x5FA83A), Color(hex: 0x8A5A35), Color(hex: 0x5FA83A))
        case .paper: return (Color(hex: 0xF1EEE4), Color(hex: 0xD3CCB8), nil)
        case .purpur: return (Color(hex: 0xB487B4), Color(hex: 0x9A6E9A), nil)
        case .fabric: return (Color(hex: 0xDBD0B4), Color(hex: 0xBFB291), Color(hex: 0x38342A))
        case .forge: return (Color(hex: 0x5B5E63), Color(hex: 0x404247), nil)
        case .neoforge: return (Color(hex: 0xE2873A), Color(hex: 0xB4642A), nil)
        }
    }
}

struct IsoBlock: View {
    let top: Color
    let side: Color
    var topStrip: Color?
    var seed: UInt64 = 1

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let cx = w / 2
            let topY = h * 0.04, midY = h * 0.29, botY = h * 0.96, edgeY = h * 0.71
            let left = w * 0.07, right = w * 0.93
            let n = 4
            var rng = SplitMix64(seed)

            func face(_ o: CGPoint, _ u: CGVector, _ v: CGVector, _ color: (Int, Int) -> Color) {
                for i in 0..<n {
                    for j in 0..<n {
                        let a = CGFloat(i) / CGFloat(n), b = CGFloat(j) / CGFloat(n), s = 1 / CGFloat(n)
                        var p = Path()
                        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: o.x + u.dx * x + v.dx * y, y: o.y + u.dy * x + v.dy * y) }
                        p.move(to: pt(a, b)); p.addLine(to: pt(a + s, b)); p.addLine(to: pt(a + s, b + s)); p.addLine(to: pt(a, b + s)); p.closeSubpath()
                        ctx.fill(p, with: .color(color(i, j)))
                        ctx.stroke(p, with: .color(color(i, j)), lineWidth: 0.6)
                    }
                }
            }
            // Верх
            face(CGPoint(x: cx, y: topY), CGVector(dx: right - cx, dy: midY - topY), CGVector(dx: left - cx, dy: midY - topY)) { _, _ in
                shade(top, (rng.double() - 0.5) * 0.22)
            }
            // Левая грань
            face(CGPoint(x: left, y: midY), CGVector(dx: cx - left, dy: (midY + (midY - topY)) - midY), CGVector(dx: 0, dy: edgeY - midY)) { _, j in
                let base = (topStrip != nil && j == 0) ? topStrip! : side
                return shade(base, -0.18 + (rng.double() - 0.5) * 0.18)
            }
            // Правая грань
            let centerMid = CGPoint(x: cx, y: midY + (midY - topY))
            face(centerMid, CGVector(dx: right - cx, dy: midY - centerMid.y), CGVector(dx: 0, dy: botY - centerMid.y)) { _, j in
                let base = (topStrip != nil && j == 0) ? topStrip! : side
                return shade(base, -0.34 + (rng.double() - 0.5) * 0.18)
            }
        }
    }
}

/// Иконка приложения (рендерится в PNG командой --render-icon при сборке).
struct AppIconView: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 185, style: .continuous)
        ZStack {
            Canvas { ctx, size in
                PixelBanner.draw(ctx: ctx, size: size, seed: 11, biome: .dusk, fadeTo: Color(hex: 0x090E0B))
            }
            .frame(width: 824, height: 824)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.white.opacity(0.1), lineWidth: 6))
            .shadow(color: .black.opacity(0.45), radius: 22, y: 12)
            IsoBlock(top: Color(hex: 0x6CC04A), side: Color(hex: 0x8A5A35), topStrip: Color(hex: 0x6CC04A), seed: 7)
                .frame(width: 470, height: 470)
                .shadow(color: Color(hex: 0x9BE68F).opacity(0.5), radius: 40)
                .offset(y: 30)
        }
        .frame(width: 1024, height: 1024)
    }
}
