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

struct PixelBanner: View {
    let seed: UInt64
    let biome: BannerBiome

    var body: some View {
        Canvas(rendersAsynchronously: true) { ctx, size in
            PixelBanner.draw(ctx: ctx, size: size, seed: seed, biome: biome)
        }
        .drawingGroup()
    }

    private struct Palette {
        var skyTop: Color, skyBottom: Color
        var top: Color, sub: Color, deep: Color
        var liquid: Color?
        var stars = false, clouds = true, sun: Color? = Color(hex: 0xFFF3A0)
        var trees: (trunk: Color, leaves: Color)?
        var cactus = false, pillars = false
    }

    private static func palette(_ b: BannerBiome) -> Palette {
        switch b {
        case .plains:
            return Palette(skyTop: Color(hex: 0x6FA8FF), skyBottom: Color(hex: 0xBFE0FF), top: Color(hex: 0x5FA83A), sub: Color(hex: 0x8A5A35), deep: Color(hex: 0x7D7D7D),
                           liquid: Color(hex: 0x3A6FE0), trees: (Color(hex: 0x6B4F2A), Color(hex: 0x3F8F2A)))
        case .forest:
            return Palette(skyTop: Color(hex: 0x4A3E8F), skyBottom: Color(hex: 0xF29A5C), top: Color(hex: 0x4E8F30), sub: Color(hex: 0x7A4E2E), deep: Color(hex: 0x6B6B70),
                           liquid: Color(hex: 0x2E5BB8), sun: Color(hex: 0xFFB35C), trees: (Color(hex: 0x5A3F22), Color(hex: 0x2F6E25)))
        case .snowy:
            return Palette(skyTop: Color(hex: 0x8FB2D9), skyBottom: Color(hex: 0xDDE8F2), top: Color(hex: 0xF4F8FB), sub: Color(hex: 0x7C5A3C), deep: Color(hex: 0x76797E),
                           liquid: Color(hex: 0x8FB8E8), sun: Color(hex: 0xFFFBE0), trees: (Color(hex: 0x4A3520), Color(hex: 0x2C4A33)))
        case .desert:
            return Palette(skyTop: Color(hex: 0x5C9BEB), skyBottom: Color(hex: 0xF5DDA8), top: Color(hex: 0xE6D08E), sub: Color(hex: 0xD4B26E), deep: Color(hex: 0xB89A5E),
                           liquid: nil, clouds: false, cactus: true)
        case .nether:
            return Palette(skyTop: Color(hex: 0x2A0A0A), skyBottom: Color(hex: 0x7A2418), top: Color(hex: 0x8E2F2F), sub: Color(hex: 0x6E2222), deep: Color(hex: 0x4A1717),
                           liquid: Color(hex: 0xF07A1A), clouds: false, sun: nil)
        case .end:
            return Palette(skyTop: Color(hex: 0x0E0818), skyBottom: Color(hex: 0x2E1F45), top: Color(hex: 0xDCD9A0), sub: Color(hex: 0xC9C58A), deep: Color(hex: 0xAEAA72),
                           liquid: nil, stars: true, clouds: false, sun: nil, pillars: true)
        case .night:
            return Palette(skyTop: Color(hex: 0x070B1E), skyBottom: Color(hex: 0x1C2850), top: Color(hex: 0x2F5A25), sub: Color(hex: 0x4E3420), deep: Color(hex: 0x45464B),
                           liquid: Color(hex: 0x1C3470), stars: true, sun: Color(hex: 0xE8ECF5), trees: (Color(hex: 0x3A2A18), Color(hex: 0x1F4A1C)))
        }
    }

    static func draw(ctx: GraphicsContext, size: CGSize, seed: UInt64, biome: BannerBiome) {
        var rng = SplitMix64(seed)
        let pal = palette(biome)
        let b = min(26, max(10, (size.height / 16).rounded()))
        let cols = Int(size.width / b) + 2
        let rows = Int(size.height / b) + 1

        // Небо
        ctx.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .linearGradient(Gradient(colors: [pal.skyTop, pal.skyBottom]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height * 0.75)))

        if pal.stars {
            for _ in 0..<Int(size.width / 9) {
                let x = rng.double() * size.width, y = rng.double() * size.height * 0.6
                let s = rng.double() < 0.2 ? 3.0 : 2.0
                ctx.fill(Path(CGRect(x: x, y: y, width: s, height: s)), with: .color(.white.opacity(0.4 + rng.double() * 0.6)))
            }
        }
        if let sun = pal.sun {
            let s = b * 2.6
            let x = size.width * (0.62 + rng.double() * 0.25), y = size.height * 0.12
            ctx.fill(Path(CGRect(x: x - s * 0.25, y: y - s * 0.25, width: s * 1.5, height: s * 1.5)), with: .color(sun.opacity(0.18)))
            ctx.fill(Path(CGRect(x: x, y: y, width: s, height: s)), with: .color(sun))
        }
        if pal.clouds {
            for _ in 0..<max(3, cols / 12) {
                let cx = rng.double() * size.width, cy = size.height * (0.06 + rng.double() * 0.22)
                let w = Int(4 + rng.int(0...6)), h = 1 + rng.int(0...1)
                for i in 0..<w {
                    for j in 0..<h where !(j == h - 1 && (i == 0 || i == w - 1) && h > 1) {
                        ctx.fill(Path(CGRect(x: cx + CGFloat(i) * b, y: cy + CGFloat(j) * b * 0.8, width: b, height: b * 0.8)),
                                 with: .color(.white.opacity(biome == .night ? 0.12 : 0.85)))
                    }
                }
            }
        }

        // Рельеф: сумма синусоид со случайными фазами
        let p1 = rng.double() * 6.28, p2 = rng.double() * 6.28, p3 = rng.double() * 6.28
        let base = Double(rows) * 0.58
        var heights: [Int] = []
        for c in 0..<cols {
            let x = Double(c)
            let h = base + sin(x * 0.11 + p1) * 2.4 + sin(x * 0.27 + p2) * 1.2 + sin(x * 0.05 + p3) * 2.8
            heights.append(Int(h.rounded()))
        }
        let seaLevel = Int(base + 2.2)

        // Колонны Энда
        if pal.pillars {
            for _ in 0..<max(2, cols / 14) {
                let c = rng.int(0...(cols - 1))
                let top = max(2, heights[c] - rng.int(5...9))
                for r in top..<heights[c] {
                    for dx in 0..<2 {
                        ctx.fill(Path(CGRect(x: CGFloat(c + dx) * b, y: CGFloat(r) * b, width: b, height: b)), with: .color(Color(hex: 0x15101F)))
                    }
                }
                ctx.fill(Path(CGRect(x: CGFloat(c) * b + b * 0.6, y: CGFloat(top - 1) * b + b * 0.3, width: b * 0.8, height: b * 0.8)), with: .color(Color(hex: 0xE58BFF)))
            }
        }

        for c in 0..<cols {
            let h = heights[c]
            let x = CGFloat(c) * b
            for r in h..<rows {
                let depth = r - h
                var color = depth == 0 ? pal.top : (depth < 4 ? pal.sub : pal.deep)
                if biome == .desert && depth >= 3 { color = pal.deep }
                color = shade(color, (rng.double() - 0.5) * 0.16)
                let rect = CGRect(x: x, y: CGFloat(r) * b, width: b + 0.5, height: b + 0.5)
                ctx.fill(Path(rect), with: .color(color))
                // «Пиксели» текстуры
                let q = b / 4
                for _ in 0..<3 {
                    let px = x + CGFloat(rng.int(0...3)) * q, py = CGFloat(r) * b + CGFloat(rng.int(0...3)) * q
                    ctx.fill(Path(CGRect(x: px, y: py, width: q, height: q)), with: .color(shade(color, -0.18 + rng.double() * 0.1)))
                }
                if depth == 0 && (biome == .plains || biome == .forest || biome == .night) {
                    // Свисающая трава на боку блока
                    ctx.fill(Path(CGRect(x: x, y: CGFloat(r) * b + b * 0.75, width: b, height: b * 0.25)), with: .color(shade(pal.sub, -0.05)))
                    for i in 0..<4 where rng.double() < 0.5 {
                        ctx.fill(Path(CGRect(x: x + CGFloat(i) * q, y: CGFloat(r) * b + b * 0.75, width: q, height: q)), with: .color(shade(pal.top, -0.1)))
                    }
                }
                if depth > 5 && biome != .nether && biome != .end && biome != .desert && rng.double() < 0.035 {
                    // Руда
                    let ore: Color = [Color(hex: 0x2B2B2B), Color(hex: 0xD8AF93), Color(hex: 0x5DE6E8), Color(hex: 0xF5DA2A)][rng.int(0...3)]
                    ctx.fill(Path(CGRect(x: x + q, y: CGFloat(r) * b + q, width: q * 2, height: q)), with: .color(ore))
                }
                if biome == .nether && depth > 1 && rng.double() < 0.02 {
                    ctx.fill(Path(CGRect(x: x + q, y: CGFloat(r) * b + q, width: q * 2, height: q * 2)), with: .color(Color(hex: 0xF6D77A)))
                }
            }
            // Вода/лава
            if let liquid = pal.liquid, h > seaLevel {
                for r in seaLevel..<h {
                    ctx.fill(Path(CGRect(x: x, y: CGFloat(r) * b, width: b + 0.5, height: b + 0.5)), with: .color(liquid.opacity(biome == .nether ? 1 : 0.85)))
                }
                ctx.fill(Path(CGRect(x: x, y: CGFloat(seaLevel) * b, width: b, height: 2)), with: .color(.white.opacity(0.25)))
            }
        }

        // Деревья и кактусы
        var c = 2
        while c < cols - 3 {
            let h = heights[c]
            if h <= seaLevel {
                if let t = pal.trees, rng.double() < (biome == .forest ? 0.35 : 0.14) {
                    let trunk = 3 + rng.int(0...2)
                    for i in 1...trunk {
                        ctx.fill(Path(CGRect(x: CGFloat(c) * b, y: CGFloat(h - i) * b, width: b, height: b)), with: .color(shade(t.trunk, (rng.double() - 0.5) * 0.15)))
                    }
                    let topRow = h - trunk
                    let spruce = biome == .snowy
                    for dy in -2...0 {
                        let half = spruce ? (dy == -2 ? 0 : (dy == -1 ? 1 : 2)) : (dy == -2 ? 1 : 2)
                        for dx in -half...half {
                            let lc = shade(t.leaves, (rng.double() - 0.5) * 0.25)
                            ctx.fill(Path(CGRect(x: CGFloat(c + dx) * b, y: CGFloat(topRow + dy) * b, width: b, height: b)), with: .color(lc))
                            if spruce && dy == -2 {
                                ctx.fill(Path(CGRect(x: CGFloat(c + dx) * b, y: CGFloat(topRow + dy) * b, width: b, height: b * 0.3)), with: .color(.white.opacity(0.9)))
                            }
                        }
                    }
                    c += 4
                    continue
                }
                if pal.cactus && rng.double() < 0.12 {
                    let hgt = 2 + rng.int(0...1)
                    for i in 1...hgt {
                        ctx.fill(Path(CGRect(x: CGFloat(c) * b + b * 0.1, y: CGFloat(h - i) * b, width: b * 0.8, height: b)), with: .color(shade(Color(hex: 0x4E8C2E), (rng.double() - 0.5) * 0.2)))
                    }
                    c += 3
                    continue
                }
            }
            c += 1
        }

        // Затемнение снизу — для читаемости текста поверх
        ctx.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .linearGradient(Gradient(colors: [.clear, .black.opacity(0.65)]),
                                       startPoint: CGPoint(x: 0, y: size.height * 0.35), endPoint: CGPoint(x: 0, y: size.height)))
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
        ZStack {
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x3A3B3E), Color(hex: 0x1A1A1C)], startPoint: .top, endPoint: .bottom))
                .frame(width: 824, height: 824)
                .overlay(
                    RoundedRectangle(cornerRadius: 185, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.08), lineWidth: 6)
                        .frame(width: 824, height: 824)
                )
                .shadow(color: .black.opacity(0.4), radius: 20, y: 10)
            IsoBlock(top: Color(hex: 0x5FA83A), side: Color(hex: 0x8A5A35), topStrip: Color(hex: 0x5FA83A), seed: 7)
                .frame(width: 560, height: 560)
                .offset(y: -20)
            // «Индикаторы сервера»
            HStack(spacing: 18) {
                ForEach(0..<3) { i in
                    RoundedRectangle(cornerRadius: 4)
                        .fill(i == 0 ? Color(hex: 0x5DD141) : Color(hex: 0x5DD141).opacity(0.35))
                        .frame(width: 46, height: 22)
                }
            }
            .offset(y: 320)
        }
        .frame(width: 1024, height: 1024)
    }
}
