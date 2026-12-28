import SwiftUI

// The Grove's tree: a generative fractal tree. Each branch splits into two (now and then three)
// at the branching angle, each child a little shorter (the length ratio), down to the set depth.
// Twigs lean gently back toward upright, some stop early so the leaves sit at many heights, and
// the whole tree sways in the wind, the thin branches more than the trunk. It grows from the
// ground up: `grow` runs from 0 (a seed) to depth + 1 (fully grown).
//
// The same seed always grows the same tree, so Regenerate just picks a new seed.

fileprivate func cl(_ x: Double, _ a: Double = 0, _ b: Double = 1) -> Double { min(b, max(a, x)) }

enum TreePalette: String, Codable, CaseIterable, Identifiable {
    case sakura, emerald, autumn, moonlight
    var id: String { rawValue }
    var name: String {
        switch self {
        case .sakura: return "Sakura"
        case .emerald: return "Emerald"
        case .autumn: return "Autumn"
        case .moonlight: return "Moonlight"
        }
    }
    typealias RGB = (Double, Double, Double)
    var bark: RGB {
        switch self {
        case .sakura: return (0.30, 0.21, 0.19)
        case .emerald: return (0.24, 0.17, 0.11)
        case .autumn: return (0.22, 0.15, 0.10)
        case .moonlight: return (0.42, 0.44, 0.52)
        }
    }
    var barkLit: RGB {
        switch self {
        case .sakura: return (0.52, 0.40, 0.36)
        case .emerald: return (0.45, 0.34, 0.22)
        case .autumn: return (0.42, 0.30, 0.20)
        case .moonlight: return (0.72, 0.75, 0.84)
        }
    }
    var leaves: [RGB] {
        switch self {
        case .sakura: return [(0.55, 0.75, 0.42), (0.68, 0.82, 0.50), (0.48, 0.68, 0.38)]
        case .emerald: return [(0.16, 0.48, 0.26), (0.30, 0.62, 0.30), (0.48, 0.74, 0.34)]
        case .autumn: return [(0.92, 0.45, 0.12), (0.98, 0.68, 0.18), (0.78, 0.22, 0.12), (0.95, 0.82, 0.30)]
        case .moonlight: return [(0.62, 0.78, 0.98), (0.78, 0.88, 1.0), (0.70, 0.70, 0.98)]
        }
    }
    var blossoms: [RGB] {
        switch self {
        case .sakura: return [(1.0, 0.80, 0.86), (1.0, 0.66, 0.76), (1.0, 0.93, 0.95)]
        case .emerald: return [(1.0, 0.98, 0.92), (1.0, 0.92, 0.70)]
        case .autumn: return [(1.0, 0.85, 0.55), (1.0, 0.72, 0.45)]
        case .moonlight: return [(0.92, 0.86, 1.0), (1.0, 1.0, 1.0)]
        }
    }
    /// a swatch for the palette picker
    var swatch: [Color] { (blossoms.prefix(1) + leaves.prefix(2)).map { Color(red: $0.0, green: $0.1, blue: $0.2) } }
}

enum TreeOverlay: String, Codable, CaseIterable, Identifiable {
    case none, leaves, blossoms
    var id: String { rawValue }
    var name: String { self == .none ? "Bare" : (self == .leaves ? "Leaves" : "Blossoms") }
}

/// How the player has shaped their tree. Kept on this phone.
struct TreeStyle: Codable, Equatable {
    var angle = 24.0          // degrees between a branch and each child
    var depth = 9             // how many times it splits
    var ratio = 0.74          // each child's length against its parent's
    var wind = 0.4            // how much it sways, 0 to 1
    var palette = TreePalette.sakura
    var overlay = TreeOverlay.blossoms
    var seed: UInt64 = 7

    private static let key = "nmind.tree.v1"
    static func load() -> TreeStyle {
        guard let d = UserDefaults.standard.data(forKey: key), let s = try? JSONDecoder().decode(TreeStyle.self, from: d) else { return TreeStyle() }
        return s
    }
    func save() { if let d = try? JSONEncoder().encode(self) { UserDefaults.standard.set(d, forKey: TreeStyle.key) } }
}

/// A small, fast, repeatable random source (SplitMix64).
struct SeededRandom {
    private var x: UInt64
    init(_ seed: UInt64) { x = seed &* 0x9E37_79B9_7F4A_7C15 &+ 1 }
    mutating func next() -> Double {
        x = x &+ 0x9E37_79B9_7F4A_7C15
        var z = x
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
    }
    mutating func r(_ a: Double, _ b: Double) -> Double { a + (b - a) * next() }
}

/// What the scene changes from frame to frame.
struct TreeLook {
    var grow = 99.0              // 0 seed to depth + 1 fully grown
    var wind = 0.4               // sway, 0 to about 2
    var overlay: TreeOverlay? = nil      // nil: the style's
    var palette: TreePalette? = nil      // nil: the style's
    var leafAmount = 1.0         // 0 to 1: how many leaves or blossoms show
    var autumn = 0.0             // 0 to 1: leaves turn to autumn colours
    var snow = 0.0               // 0 to 1: snow along the branches
}

final class FractalTree {
    struct Branch {
        let parent: Int
        let depth: Int
        let rel: Double
        let length: Double
        let width0: Double, width1: Double
        let phase: Double
        var tip = false
    }
    struct Leaf { let branch: Int; let angle: Double; let dist: Double; let size: Double; let color: Int; let shade: Double }

    private(set) var style: TreeStyle
    private(set) var branches: [Branch] = []
    private(set) var leaves: [Leaf] = []
    /// branch ends on screen from the last draw, for games that need them
    private(set) var ends: [CGPoint] = []
    private(set) var tips: [Int] = []

    init(_ style: TreeStyle) {
        self.style = style
        generate()
    }

    func update(_ s: TreeStyle) {
        guard s != style else { return }
        style = s
        generate()
    }

    private func generate() {
        var rng = SeededRandom(style.seed)
        branches = []
        let maxD = style.depth
        let a = style.angle * Double.pi / 180
        func grow(_ parent: Int, _ d: Int, _ rel: Double, _ length: Double, _ width: Double) {
            let i = branches.count
            branches.append(Branch(parent: parent, depth: d, rel: rel, length: length, width0: width, width1: width * 0.70,
                                   phase: rng.r(0, 6.28)))
            if d >= maxD { branches[i].tip = true; return }
            // some twigs stop early, so the leaves sit at many heights and the crown fills out
            if d >= maxD - 3 && rng.next() < 0.16 { branches[i].tip = true; return }
            let n = (d >= 2 && d < maxD - 1 && rng.next() < 0.22) ? 3 : 2
            for k in 0..<n {
                var ra: Double
                if n == 2 { ra = (k == 0 ? -1 : 1) * a * rng.r(0.7, 1.25) }
                else { ra = [-a * rng.r(0.8, 1.2), rng.r(-0.15, 0.15), a * rng.r(0.8, 1.2)][k] }
                ra += rng.r(-0.08, 0.08)
                let ln = length * style.ratio * rng.r(0.70, 1.10) * (n == 3 && k == 1 ? 0.9 : 1)
                grow(i, d + 1, ra, ln, width * 0.70)
            }
        }
        grow(-1, 0, rng.r(-0.05, 0.05), 1.0, 1.0)
        // leaves (or blossoms) round the tips and the last few splits
        var lr = SeededRandom(style.seed &* 31 &+ 5)
        leaves = []
        tips = []
        for (i, b) in branches.enumerated() where b.depth >= maxD - 3 && (b.tip || b.depth >= maxD - 1) {
            if b.tip { tips.append(i) }
            let n = b.tip ? 5 : 2
            for _ in 0..<n {
                leaves.append(Leaf(branch: i, angle: lr.r(-1.3, 1.3), dist: lr.r(0.3, 1.4), size: lr.r(6, 10),
                                   color: Int(lr.next() * 8), shade: lr.r(0.8, 1.12)))
            }
        }
    }

    /// Lays the tree out from its base at `origin`, `scale` points for the trunk's length.
    /// Returns branch starts, ends, angles and how far each has grown.
    private func layout(origin: CGPoint, scale: Double, look: TreeLook, t: Double)
        -> (s: [CGPoint], e: [CGPoint], a: [Double], f: [Double], w0: [Double], w1: [Double]) {
        let n = branches.count, maxD = Double(style.depth)
        var S = [CGPoint](repeating: .zero, count: n), E = S
        var A = [Double](repeating: 0, count: n), F = A, W0 = A, W1 = A
        let wf = cl(look.grow / (maxD + 1))
        for i in 0..<n {
            let b = branches[i]
            let d = Double(b.depth)
            let sway = look.wind * (0.015 + 0.05 * d / maxD) * sin(t * 0.9 + b.phase + d * 0.4) + look.wind * 0.03 * (d / maxD) * sin(t * 0.37)
            let a0: Double, s: CGPoint, fp: Double
            if b.parent < 0 { a0 = -Double.pi / 2; s = origin; fp = 1 } else { a0 = A[b.parent]; s = E[b.parent]; fp = F[b.parent] }
            var a = a0 + b.rel + sway
            if b.depth > 0 { a += 0.12 * (-Double.pi / 2 - a) }
            var f = fp >= 1 ? cl(look.grow - d) : 0
            f = f * f * (3 - 2 * f)
            let L = b.length * scale * f
            A[i] = a; S[i] = s; F[i] = f
            E[i] = CGPoint(x: Double(s.x) + L * cos(a), y: Double(s.y) + L * sin(a))
            W0[i] = b.width0 * scale * 0.085 * (0.35 + 0.65 * wf)
            W1[i] = b.width1 * scale * 0.085 * (0.35 + 0.65 * wf)
        }
        return (S, E, A, F, W0, W1)
    }

    /// Draws the tree, its ground shadow and its leaves or blossoms.
    func draw(_ ctx: inout GraphicsContext, origin: CGPoint, scale: Double, look: TreeLook, t: Double) {
        let L = layout(origin: origin, scale: scale, look: look, t: t)
        ends = L.e
        let pal = look.palette ?? style.palette
        let maxD = style.depth
        func color(_ c: TreePalette.RGB, _ k: Double = 1, _ a: Double = 1) -> Color {
            Color(red: min(1, c.0 * k), green: min(1, c.1 * k), blue: min(1, c.2 * k)).opacity(a)
        }
        // the ground shadow, wider as the crown fills
        let sw = scale * 1.4 * (0.3 + 0.7 * cl(look.grow / Double(maxD + 1)))
        ctx.fill(Path(ellipseIn: CGRect(x: Double(origin.x) - sw, y: Double(origin.y) - scale * 0.04, width: sw * 2, height: scale * 0.12)),
                 with: .radialGradient(Gradient(colors: [Color.black.opacity(0.45), .clear]), center: CGPoint(x: origin.x, y: Double(origin.y) + scale * 0.02),
                                       startRadius: 0, endRadius: sw))
        // branches, one path per depth, each a tapered quad with a round joint
        var lit = Path()
        for d in 0...maxD {
            var p = Path()
            for i in 0..<branches.count where branches[i].depth == d && L.f[i] > 0.001 {
                let s = L.s[i], e = L.e[i], a = L.a[i]
                let nx = -sin(a), ny = cos(a)
                let w0 = L.w0[i], w1 = L.w1[i] * L.f[i] + L.w0[i] * (1 - L.f[i])
                p.move(to: CGPoint(x: Double(s.x) + nx * w0, y: Double(s.y) + ny * w0))
                p.addLine(to: CGPoint(x: Double(e.x) + nx * w1, y: Double(e.y) + ny * w1))
                p.addLine(to: CGPoint(x: Double(e.x) - nx * w1, y: Double(e.y) - ny * w1))
                p.addLine(to: CGPoint(x: Double(s.x) - nx * w0, y: Double(s.y) - ny * w0))
                p.closeSubpath()
                p.addEllipse(in: CGRect(x: Double(e.x) - w1, y: Double(e.y) - w1, width: w1 * 2, height: w1 * 2))
                // the side toward the light (upper left) catches it
                if w0 > 1.5 {
                    let side: Double = nx < 0 ? 1 : -1
                    lit.move(to: CGPoint(x: Double(s.x) + side * nx * w0 * 0.9, y: Double(s.y) + side * ny * w0 * 0.9))
                    lit.addLine(to: CGPoint(x: Double(e.x) + side * nx * w1 * 0.9, y: Double(e.y) + side * ny * w1 * 0.9))
                    lit.addLine(to: CGPoint(x: Double(e.x) + side * nx * w1 * 0.2, y: Double(e.y) + side * ny * w1 * 0.2))
                    lit.addLine(to: CGPoint(x: Double(s.x) + side * nx * w0 * 0.2, y: Double(s.y) + side * ny * w0 * 0.2))
                    lit.closeSubpath()
                }
            }
            let k = Double(d) / Double(maxD)
            let c = (pal.bark.0 * (1 - 0.25 * k) + pal.barkLit.0 * 0.25 * k,
                     pal.bark.1 * (1 - 0.25 * k) + pal.barkLit.1 * 0.25 * k,
                     pal.bark.2 * (1 - 0.25 * k) + pal.barkLit.2 * 0.25 * k)
            ctx.fill(p, with: .color(color(c)))
        }
        ctx.fill(lit, with: .color(color(pal.barkLit, 1, 0.45)))
        // snow along the tops of the bigger branches
        if look.snow > 0.01 {
            var sn = Path()
            for i in 0..<branches.count where L.f[i] > 0.5 && branches[i].depth < maxD - 1 {
                let s = L.s[i], e = L.e[i]
                let w = max(1.2, L.w1[i] * 0.8)
                sn.move(to: CGPoint(x: s.x, y: Double(s.y) - L.w0[i] * 0.6)); sn.addLine(to: CGPoint(x: e.x, y: Double(e.y) - w * 0.6))
            }
            ctx.stroke(sn, with: .color(Color.white.opacity(0.85 * look.snow)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        }
        // leaves or blossoms
        let overlay = look.overlay ?? style.overlay
        guard overlay != .none, look.leafAmount > 0.01 else { return }
        let unit = scale / 160
        if overlay == .leaves {
            let cols = pal.leaves
            let autumnCols = TreePalette.autumn.leaves
            var buckets = [Path](repeating: Path(), count: cols.count + autumnCols.count)
            for (j, lf) in leaves.enumerated() where L.f[lf.branch] > 0.5 {
                if Double(j % 100) / 100 >= look.leafAmount { continue }
                let e = L.e[lf.branch], a = L.a[lf.branch] + lf.angle
                let r = lf.size * unit
                let px = Double(e.x) + cos(a) * r * lf.dist, py = Double(e.y) + sin(a) * r * lf.dist
                let turned = Double((j * 37) % 100) / 100 < look.autumn
                let bucket = turned ? cols.count + lf.color % autumnCols.count : lf.color % cols.count
                let tr = CGAffineTransform(translationX: px, y: py).rotated(by: a)
                buckets[bucket].addPath(Path(ellipseIn: CGRect(x: -r * 1.6, y: -r * 0.75, width: r * 3.2, height: r * 1.5)), transform: tr)
            }
            for (k, p) in buckets.enumerated() {
                let c = k < cols.count ? cols[k] : autumnCols[k - cols.count]
                ctx.fill(p, with: .color(color(c, 1, 0.92)))
            }
            // light on the top of the canopy
            var hi = Path()
            for (j, lf) in leaves.enumerated() where L.f[lf.branch] > 0.5 && j % 3 == 0 {
                if Double(j % 100) / 100 >= look.leafAmount { continue }
                let e = L.e[lf.branch], a = L.a[lf.branch] + lf.angle
                let r = lf.size * unit * 0.6
                let px = Double(e.x) + cos(a) * r * lf.dist - r * 0.4, py = Double(e.y) + sin(a) * r * lf.dist - r * 0.5
                hi.addEllipse(in: CGRect(x: px - r, y: py - r * 0.5, width: r * 2, height: r))
            }
            ctx.fill(hi, with: .color(Color.white.opacity(0.14)))
        } else {
            let cols = pal.blossoms
            var buckets = [Path](repeating: Path(), count: cols.count)
            var hearts = Path()
            for (j, lf) in leaves.enumerated() where L.f[lf.branch] > 0.5 {
                if Double(j % 100) / 100 >= look.leafAmount { continue }
                let e = L.e[lf.branch], a = L.a[lf.branch] + lf.angle
                let r = lf.size * unit
                let px = Double(e.x) + cos(a) * r * lf.dist, py = Double(e.y) + sin(a) * r * lf.dist
                let pr = r * 0.75
                for p5 in 0..<5 {
                    let th = Double(p5) / 5 * 2 * Double.pi + a
                    buckets[lf.color % cols.count].addEllipse(in: CGRect(x: px + cos(th) * pr * 0.9 - pr, y: py + sin(th) * pr * 0.9 - pr, width: pr * 2, height: pr * 2))
                }
                hearts.addEllipse(in: CGRect(x: px - pr * 0.45, y: py - pr * 0.45, width: pr * 0.9, height: pr * 0.9))
            }
            for (k, p) in buckets.enumerated() { ctx.fill(p, with: .color(color(cols[k], 1, 0.9))) }
            ctx.fill(hearts, with: .color(Color(red: 1, green: 0.85, blue: 0.5)))
        }
    }
}

/// The tree on its own, growing as it appears, for the start screen's tree panel.
struct TreePreview: View {
    let style: TreeStyle
    let grownAt: Date
    @State private var tree = FractalTree(TreeStyle())

    var body: some View {
        TimelineView(.animation) { tl in
            Canvas { ctx, size in
                tree.update(style)
                let t = tl.date.timeIntervalSinceReferenceDate
                let since = tl.date.timeIntervalSince(grownAt)
                let full = Double(style.depth + 1)
                // grows over about four seconds, quick at first and easing in
                let g = full * (1 - pow(1 - min(1, since / 4.0), 2))
                let w = Double(size.width), h = Double(size.height)
                ctx.fill(Path(CGRect(origin: .zero, size: size)),
                         with: .radialGradient(Gradient(colors: [Color(red: 0.26, green: 0.16, blue: 0.30).opacity(0.7), .clear]),
                                               center: CGPoint(x: w / 2, y: h * 0.45), startRadius: 0, endRadius: h * 0.7))
                tree.draw(&ctx, origin: CGPoint(x: w / 2, y: h * 0.93), scale: h * 0.25 * pow(0.74 / style.ratio, 0.6),
                          look: TreeLook(grow: g, wind: style.wind), t: t)
            }
        }
    }
}

/// The start screen's tree panel: shape your tree, watch it grow, and regrow it anew.
struct TreeShaper: View {
    @State private var style = TreeStyle.load()
    @State private var grownAt = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("SHAPE YOUR TREE").font(.caption2.weight(.semibold)).tracking(1.2).foregroundStyle(Palette.teal)
                Spacer()
                Button(action: { style.seed = UInt64.random(in: 1...UInt64(Int32.max)); grownAt = Date() }) {
                    Label("Regenerate", systemImage: "arrow.triangle.2.circlepath")
                        .font(.footnote.weight(.semibold)).foregroundStyle(Palette.foam)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Capsule().fill(Palette.current.opacity(0.6)))
                }
            }
            TreePreview(style: style, grownAt: grownAt)
                .frame(height: 260)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            slider("Branch angle", value: $style.angle, range: 12...40, text: "\(Int(style.angle))°")
            slider("Depth", value: Binding(get: { Double(style.depth) }, set: { style.depth = Int($0.rounded()) }), range: 6...10, step: 1,
                   text: "\(style.depth)")
            slider("Branch length", value: $style.ratio, range: 0.62...0.82, text: "\(Int((style.ratio * 100).rounded()))%")
            slider("Wind", value: $style.wind, range: 0...1, text: style.wind < 0.05 ? "Still" : "\(Int((style.wind * 100).rounded()))%")
            HStack(spacing: 8) {
                ForEach(TreePalette.allCases) { p in
                    Button(action: { style.palette = p }) {
                        VStack(spacing: 4) {
                            HStack(spacing: 2) { ForEach(0..<p.swatch.count, id: \.self) { i in Circle().fill(p.swatch[i]).frame(width: 9, height: 9) } }
                            Text(p.name).font(.caption2).foregroundStyle(style.palette == p ? Palette.foam : Palette.mist)
                        }
                        .padding(.vertical, 6).frame(maxWidth: .infinity)
                        .background(RoundedRectangle(cornerRadius: 10).stroke(style.palette == p ? Palette.teal : Palette.current, lineWidth: style.palette == p ? 1.5 : 1))
                    }
                }
            }
            Picker("Overlay", selection: $style.overlay) {
                ForEach(TreeOverlay.allCases) { o in Text(o.name).tag(o) }
            }
            .pickerStyle(.segmented)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Palette.current.opacity(0.35)))
        .onChange(of: style) { _, s in s.save() }
        .onChange(of: style.depth) { _, _ in grownAt = Date() }
        .onAppear { grownAt = Date() }
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double? = nil, text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.footnote).foregroundStyle(Palette.foam)
                Spacer()
                Text(text).font(.system(.footnote, design: .monospaced)).foregroundStyle(Palette.mist)
            }
            if let st = step { Slider(value: value, in: range, step: st).tint(Palette.teal) }
            else { Slider(value: value, in: range).tint(Palette.teal) }
        }
    }
}
