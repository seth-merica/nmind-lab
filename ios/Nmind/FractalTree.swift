import SwiftUI
import UIKit

// The Grove's tree: a generative fractal tree. Each split has a leader that carries on and a side
// branch (now and then two) at the branching angle, each a little shorter (the length ratio), down
// to the set depth. Limbs curve, taper, lean toward and away from you, and are lit from the upper
// left; the trunk flares into roots. Leaves or blossoms grow in lit clusters, the ones behind the
// tree darker. The whole tree sways in the wind, the thin branches more than the trunk. It grows
// from the ground up: `grow` runs from 0 (a seed) to depth + 1 (fully grown).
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
        case .sakura: return (0.26, 0.19, 0.17)
        case .emerald: return (0.22, 0.16, 0.11)
        case .autumn: return (0.21, 0.15, 0.10)
        case .moonlight: return (0.36, 0.38, 0.46)
        }
    }
    var barkLit: RGB {
        switch self {
        case .sakura: return (0.62, 0.50, 0.46)
        case .emerald: return (0.55, 0.44, 0.32)
        case .autumn: return (0.52, 0.40, 0.28)
        case .moonlight: return (0.78, 0.82, 0.92)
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
        let rel: Double          // turn from the parent, in the picture
        let zrel: Double         // how much it leans toward you (+) or away (-)
        let length: Double
        let width0: Double, width1: Double
        let bend: Double         // how much the limb curves, -1 to 1
        let phase: Double
        var tip = false
    }
    /// A cluster of leaves or blossoms at a branch end.
    struct Cluster { let branch: Int; let dx: Double; let dy: Double; let size: Double; let variant: Int; let rot: Double; let h: Double }

    private(set) var style: TreeStyle
    private(set) var branches: [Branch] = []
    private(set) var clusters: [Cluster] = []
    /// branch ends on screen from the last draw, for games that need them
    private(set) var ends: [CGPoint] = []
    private(set) var tips: [Int] = []
    /// the crown's reach when fully grown, in trunk lengths: to the side, and up
    private var reachX = 1.0, reachUp = 2.0
    private var clusterR = 0.1

    /// light falls from the upper left
    static let light = (-0.62, -0.78)

    init(_ style: TreeStyle) {
        self.style = style
        generate()
    }

    func update(_ s: TreeStyle) {
        guard s != style else { return }
        style = s
        generate()
    }

    /// The tree's shape. Each split has a leader that carries on and one side branch (sometimes
    /// two) at the branching angle, so it grows unevenly like a real tree. Limbs lean toward and
    /// away from you, curve a little, and thin as they go.
    private func generate() {
        var rng = SeededRandom(style.seed)
        branches = []
        let maxD = style.depth
        let a = style.angle * Double.pi / 180
        let ratio = style.ratio
        func grow(_ parent: Int, _ d: Int, _ rel: Double, _ zrel: Double, _ length: Double, _ width: Double) {
            let i = branches.count
            branches.append(Branch(parent: parent, depth: d, rel: rel, zrel: zrel, length: length, width0: width, width1: width * 0.80,
                                   bend: rng.r(-1, 1), phase: rng.r(0, 6.28)))
            if d >= maxD { branches[i].tip = true; return }
            if d >= maxD - 3 && rng.next() < 0.14 { branches[i].tip = true; return }
            let side: Double = rng.next() < 0.5 ? -1 : 1
            let leadRel = side * a * rng.r(0.25, 0.55)
            let leadZ = rng.r(-0.4, 0.4)
            let leadLen = length * ratio * rng.r(0.92, 1.08)
            grow(i, d + 1, leadRel, leadZ, leadLen, width * 0.80)
            let sideRel = -side * a * rng.r(0.95, 1.45)
            let sideZ = rng.r(-0.9, 0.9)
            let sideLen = length * ratio * rng.r(0.82, 1.0)
            grow(i, d + 1, sideRel, sideZ, sideLen, width * 0.66)
            if d >= 1 && d < maxD - 1 && rng.next() < 0.30 {
                let thirdRel = side * a * rng.r(1.0, 1.5)
                let thirdZ = rng.r(-0.9, 0.9)
                let thirdLen = length * ratio * rng.r(0.60, 0.85)
                grow(i, d + 1, thirdRel, thirdZ, thirdLen, width * 0.55)
            }
        }
        grow(-1, 0, rng.r(-0.06, 0.06), 0, 0.78, 1.0)
        tips = branches.indices.filter { branches[$0].tip }
        // clusters of leaves or blossoms at the tips and the last two splits
        var lr = SeededRandom(style.seed &* 31 &+ 5)
        clusters = []
        for (i, b) in branches.enumerated() where b.tip || b.depth >= maxD - 2 {
            clusters.append(Cluster(branch: i, dx: lr.r(-0.3, 0.3), dy: lr.r(-0.45, 0.05), size: lr.r(0.8, 1.25),
                                    variant: Int(lr.next() * 4) % 4, rot: lr.r(-0.5, 0.5), h: lr.next()))
        }
        clusterR = 0.42 / sqrt(max(1, Double(clusters.count)) / 40)
        // how far the grown crown reaches, so it can be fitted on the screen
        let L = layout(origin: .zero, scale: 1, look: TreeLook(grow: Double(maxD + 1), wind: 0), t: 0)
        var rx = 0.1, up = 0.1
        for e in L.e { rx = max(rx, abs(Double(e.x))); up = max(up, -Double(e.y)) }
        reachX = rx + clusterR * 1.1
        reachUp = up + clusterR
    }

    /// The trunk length in points that fits the grown tree in `bounds` above `origin`, at most `scale`.
    func fittedScale(_ scale: Double, origin: CGPoint, bounds: CGSize) -> Double {
        let w = Double(bounds.width), h = Double(bounds.height)
        return max(1, min(scale, 0.46 * w / reachX, (Double(origin.y) - 0.05 * h) / reachUp))
    }

    struct Layout {
        var s: [CGPoint], e: [CGPoint], c: [CGPoint]
        var a: [Double], f: [Double], z: [Double], w0: [Double], w1: [Double]
    }

    /// Lays the tree out from its base at `origin`, `scale` points for the trunk's length.
    private func layout(origin: CGPoint, scale: Double, look: TreeLook, t: Double) -> Layout {
        let n = branches.count, maxD = Double(style.depth)
        var L = Layout(s: [CGPoint](repeating: .zero, count: n), e: [CGPoint](repeating: .zero, count: n), c: [CGPoint](repeating: .zero, count: n),
                       a: [Double](repeating: 0, count: n), f: [Double](repeating: 0, count: n), z: [Double](repeating: 0, count: n),
                       w0: [Double](repeating: 0, count: n), w1: [Double](repeating: 0, count: n))
        let wf = cl(look.grow / (maxD + 1))
        let wScale = scale * 0.075 * (0.35 + 0.65 * wf)
        for i in 0..<n {
            let b = branches[i]
            let d = Double(b.depth)
            let sway1: Double = look.wind * (0.012 + 0.05 * d / maxD) * sin(t * 0.9 + b.phase + d * 0.4)
            let sway2: Double = look.wind * 0.03 * (d / maxD) * sin(t * 0.37)
            var a0 = -Double.pi / 2, s = origin, fp = 1.0, z0 = 0.0
            if b.parent >= 0 { a0 = L.a[b.parent]; s = L.e[b.parent]; fp = L.f[b.parent]; z0 = L.z[b.parent] }
            var a = a0 + b.rel + sway1 + sway2
            if b.depth > 0 { a += 0.07 * (-Double.pi / 2 - a) }
            var f = fp >= 1 ? cl(look.grow - d) : 0
            f = f * f * (3 - 2 * f)
            let fore = sqrt(1 - 0.45 * b.zrel * b.zrel)     // a limb toward or away from you looks shorter
            let len = b.length * scale * f * fore
            let e = CGPoint(x: Double(s.x) + len * cos(a), y: Double(s.y) + len * sin(a))
            let nx = -sin(a), ny = cos(a)
            let k = b.bend * len * (0.10 + 0.08 * d / maxD)
            let c = CGPoint(x: (Double(s.x) + Double(e.x)) / 2 + nx * k, y: (Double(s.y) + Double(e.y)) / 2 + ny * k)
            L.a[i] = a; L.s[i] = s; L.e[i] = e; L.c[i] = c; L.f[i] = f
            L.z[i] = z0 + b.zrel * b.length * 0.6
            L.w0[i] = b.width0 * wScale
            L.w1[i] = b.width1 * wScale
        }
        return L
    }

    private static func qpt(_ s: CGPoint, _ c: CGPoint, _ e: CGPoint, _ t: Double) -> CGPoint {
        let u = 1 - t
        let x: Double = u * u * Double(s.x) + 2 * u * t * Double(c.x) + t * t * Double(e.x)
        let y: Double = u * u * Double(s.y) + 2 * u * t * Double(c.y) + t * t * Double(e.y)
        return CGPoint(x: x, y: y)
    }
    private static func qtan(_ s: CGPoint, _ c: CGPoint, _ e: CGPoint, _ t: Double) -> (Double, Double) {
        let dx: Double = 2 * (1 - t) * Double(c.x - s.x) + 2 * t * Double(e.x - c.x)
        let dy: Double = 2 * (1 - t) * Double(c.y - s.y) + 2 * t * Double(e.y - c.y)
        let l = max(1e-9, hypot(dx, dy))
        return (dx / l, dy / l)
    }

    /// A curved, tapering limb: its outline, the band along its lit side and the band along its
    /// shaded side.
    private static func limb(_ body: inout Path, _ lit: inout Path, _ shade: inout Path,
                             s: CGPoint, c: CGPoint, e: CGPoint, w0: Double, w1: Double, flare: Bool, bands: Bool, steps: Int = 6) {
        var left: [CGPoint] = [], right: [CGPoint] = []
        var litA: [CGPoint] = [], litB: [CGPoint] = [], shA: [CGPoint] = [], shB: [CGPoint] = []
        for j in 0...steps {
            let t = Double(j) / Double(steps)
            let p = qpt(s, c, e, t)
            let (tx, ty) = qtan(s, c, e, t)
            let nx = -ty, ny = tx
            var w = w0 + (w1 - w0) * t
            if flare { w *= 1 + 0.55 * pow(max(0, 1 - t / 0.22), 2) }
            let side: Double = nx * light.0 + ny * light.1 > 0 ? 1 : -1
            let px = Double(p.x), py = Double(p.y)
            left.append(CGPoint(x: px + nx * w, y: py + ny * w))
            right.append(CGPoint(x: px - nx * w, y: py - ny * w))
            if bands {
                litA.append(CGPoint(x: px + side * nx * w * 0.92, y: py + side * ny * w * 0.92))
                litB.append(CGPoint(x: px + side * nx * w * 0.15, y: py + side * ny * w * 0.15))
                shA.append(CGPoint(x: px - side * nx * w, y: py - side * ny * w))
                shB.append(CGPoint(x: px - side * nx * w * 0.45, y: py - side * ny * w * 0.45))
            }
        }
        body.addLines(left + right.reversed()); body.closeSubpath()
        body.addEllipse(in: CGRect(x: Double(e.x) - w1, y: Double(e.y) - w1, width: w1 * 2, height: w1 * 2))
        if bands {
            lit.addLines(litA + litB.reversed()); lit.closeSubpath()
            shade.addLines(shA + shB.reversed()); shade.closeSubpath()
        }
    }

    /// Draws the tree, its shadow and roots, and its leaves or blossoms. The crown is fitted
    /// inside `bounds`.
    func draw(_ ctx: inout GraphicsContext, origin: CGPoint, scale wanted: Double, bounds: CGSize, look: TreeLook, t: Double) {
        let scale = fittedScale(wanted, origin: origin, bounds: bounds)
        let L = layout(origin: origin, scale: scale, look: look, t: t)
        ends = L.e
        let pal = look.palette ?? style.palette
        let maxD = style.depth
        let ox = Double(origin.x), oy = Double(origin.y)
        func color(_ c: TreePalette.RGB, _ k: Double = 1, _ a: Double = 1) -> Color {
            Color(red: min(1, c.0 * k), green: min(1, c.1 * k), blue: min(1, c.2 * k)).opacity(a)
        }
        // a soft shadow on the ground, wider as the crown fills
        let wf = cl(look.grow / Double(maxD + 1))
        let sw = scale * 1.2 * (0.3 + 0.7 * wf)
        ctx.fill(Path(ellipseIn: CGRect(x: ox - sw, y: oy - scale * 0.03, width: sw * 2, height: scale * 0.10)),
                 with: .radialGradient(Gradient(colors: [Color.black.opacity(0.42), .clear]), center: CGPoint(x: ox, y: oy + scale * 0.02),
                                       startRadius: 0, endRadius: sw))

        let overlay = look.overlay ?? style.overlay
        let showLeaves = overlay != .none && look.leafAmount > 0.01
        let R = scale * clusterR
        // the clusters behind the tree first, darker, as if further off
        if showLeaves { drawClusters(&ctx, L: L, back: true, overlay: overlay, palette: pal, look: look, R: R) }

        // limbs, from the furthest to the nearest; further ones are hazier
        let order = branches.indices.filter { L.f[$0] > 0.001 }.sorted { L.z[$0] < L.z[$1] }
        var bodies = [Path](repeating: Path(), count: 3), lits = bodies, shades = bodies
        for i in order {
            let w0 = L.w0[i], w1 = L.w1[i] * L.f[i] + L.w0[i] * (1 - L.f[i])
            let haze = cl(-L.z[i] * 0.8)
            let bucket = haze > 0.5 ? 0 : (haze > 0.15 ? 1 : 2)
            FractalTree.limb(&bodies[bucket], &lits[bucket], &shades[bucket], s: L.s[i], c: L.c[i], e: L.e[i], w0: w0, w1: w1,
                             flare: branches[i].depth == 0, bands: w0 > 0.8)
        }
        let hazeCol: TreePalette.RGB = (0.16, 0.14, 0.24)
        for k in 0..<3 {
            let haze = [0.75, 0.35, 0.0][k]
            let base: TreePalette.RGB = (pal.bark.0 * (1 - 0.35 * haze) + hazeCol.0 * 0.35 * haze,
                                         pal.bark.1 * (1 - 0.35 * haze) + hazeCol.1 * 0.35 * haze,
                                         pal.bark.2 * (1 - 0.35 * haze) + hazeCol.2 * 0.35 * haze)
            ctx.fill(bodies[k], with: .color(color(base)))
            ctx.fill(shades[k], with: .color(Color.black.opacity(0.27)))
            ctx.fill(lits[k], with: .color(color(pal.barkLit, 1, 0.43 * (1 - 0.5 * haze))))
        }
        // bark: a few dark furrows along the trunk
        if !branches.isEmpty && L.f[0] > 0.2 {
            var furrows = Path()
            for o in [-0.5, -0.15, 0.25, 0.6] {
                for j in 0...8 {
                    let tt = Double(j) / 8
                    let p = FractalTree.qpt(L.s[0], L.c[0], L.e[0], tt)
                    let (tx, ty) = FractalTree.qtan(L.s[0], L.c[0], L.e[0], tt)
                    let taper: Double = L.w0[0] + (L.w1[0] - L.w0[0]) * tt
                    let foot: Double = 1 + 0.55 * pow(max(0, 1 - tt / 0.22), 2)
                    let w: Double = taper * foot
                    let wiggle: Double = sin(tt * 9 + o * 5) * 0.8
                    let qx: Double = Double(p.x) - ty * w * o + wiggle
                    let qy: Double = Double(p.y) + tx * w * o
                    let q = CGPoint(x: qx, y: qy)
                    if j == 0 { furrows.move(to: q) } else { furrows.addLine(to: q) }
                }
            }
            ctx.stroke(furrows, with: .color(Color.black.opacity(0.24)), lineWidth: 1)
        }
        // roots spreading into the ground
        if !branches.isEmpty {
            let w = L.w0[0]
            var body = Path(), lit = Path(), shade = Path()
            for (dx, ln) in [(-1.0, 1.0), (-0.45, 0.6), (0.5, 0.7), (1.0, 0.95)] {
                let s = CGPoint(x: ox + dx * w * 0.6, y: oy - w * 0.4)
                let e = CGPoint(x: ox + dx * w * (1.6 + 1.6 * ln), y: oy + w * 0.15 * ln)
                let c = CGPoint(x: ox + dx * w * 1.3, y: oy - w * 0.05)
                FractalTree.limb(&body, &lit, &shade, s: s, c: c, e: e, w0: w * 0.42, w1: w * 0.06, flare: false, bands: true, steps: 5)
            }
            ctx.fill(body, with: .color(color(pal.bark)))
            ctx.fill(lit, with: .color(color(pal.barkLit, 1, 0.35)))
        }
        // snow along the tops of the bigger limbs
        if look.snow > 0.01 {
            var sn = Path()
            for i in order where L.f[i] > 0.5 && branches[i].depth < maxD - 1 {
                sn.move(to: CGPoint(x: L.s[i].x, y: Double(L.s[i].y) - L.w0[i] * 0.7))
                sn.addQuadCurve(to: CGPoint(x: L.e[i].x, y: Double(L.e[i].y) - L.w1[i] * 0.7),
                                control: CGPoint(x: L.c[i].x, y: Double(L.c[i].y) - L.w0[i] * 0.7))
            }
            ctx.stroke(sn, with: .color(Color.white.opacity(0.85 * look.snow)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        }
        // then the clusters in front
        if showLeaves { drawClusters(&ctx, L: L, back: false, overlay: overlay, palette: pal, look: look, R: R) }
    }

    private func drawClusters(_ ctx: inout GraphicsContext, L: Layout, back: Bool, overlay: TreeOverlay, palette: TreePalette, look: TreeLook, R: Double) {
        var resolved: [String: GraphicsContext.ResolvedImage] = [:]
        func sprite(_ v: Int, _ kind: LeafSprites.Kind) -> GraphicsContext.ResolvedImage {
            let key = "\(v)-\(kind.rawValue)"
            if let r = resolved[key] { return r }
            let r = ctx.resolve(Image(uiImage: LeafSprites.image(palette: palette, overlay: overlay, variant: v, back: back, kind: kind)))
            resolved[key] = r
            return r
        }
        let grownIn = 0.8 + 0.2 * min(1, look.leafAmount * 1.5)
        for c in clusters {
            let b = c.branch
            guard L.f[b] > 0.5, c.h < look.leafAmount, (L.z[b] < 0) == back else { continue }
            let e = L.e[b], a = L.a[b]
            let r = R * c.size * grownIn
            let size = r * 2.4
            let cx = Double(e.x) + c.dx * r, cy = Double(e.y) + c.dy * r
            var g = ctx
            g.translateBy(x: cx, y: cy)
            g.rotate(by: .radians(c.rot + 0.15 * (a + Double.pi / 2)))
            let rect = CGRect(x: -size / 2, y: -size / 2, width: size, height: size)
            g.draw(sprite(c.variant, .base), in: rect)
            if look.autumn > 0.01 && overlay == .leaves {
                g.opacity = look.autumn
                g.draw(sprite(c.variant, .autumn), in: rect)
                g.opacity = 1
            }
            if look.snow > 0.01 {
                g.opacity = look.snow
                g.draw(sprite(c.variant, .snow), in: rect)
            }
        }
    }

    /// The Grove's setting: a twilight sky with the first stars, a soft afterglow, two ranges of
    /// hills with mist between, a dark meadow of grass, and fireflies drifting.
    static func drawSetting(_ ctx: inout GraphicsContext, size: CGSize, t: Double, fireflies: Bool = true) {
        let w = Double(size.width), h = Double(size.height)
        ctx.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .linearGradient(Gradient(stops: [.init(color: Color(red: 0.05, green: 0.06, blue: 0.16), location: 0),
                                                        .init(color: Color(red: 0.20, green: 0.16, blue: 0.34), location: 0.47),
                                                        .init(color: Color(red: 0.62, green: 0.40, blue: 0.46), location: 0.78),
                                                        .init(color: Color(red: 0.62, green: 0.40, blue: 0.46), location: 1)]),
                                       startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
        ctx.fill(Path(ellipseIn: CGRect(x: 0.62 * w - 0.55 * w, y: 0.80 * h - 0.10 * h, width: 1.1 * w, height: 0.20 * h)),
                 with: .radialGradient(Gradient(colors: [Color(red: 0.95, green: 0.60, blue: 0.50).opacity(0.55), .clear]),
                                       center: CGPoint(x: 0.62 * w, y: 0.80 * h), startRadius: 0, endRadius: 0.55 * w))
        var rng = SeededRandom(5)
        var stars = Path(), dim = Path()
        for i in 0..<70 {
            let x = rng.next() * w, y = rng.next() * h * 0.5
            let r = rng.r(0.5, 1.4) * w / 440
            let tw = 0.5 + 0.5 * sin(t * 0.8 + Double(i) * 1.7)
            if y < h * 0.25 && tw > 0.3 { stars.addEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
            else { dim.addEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
        }
        ctx.fill(stars, with: .color(.white.opacity(0.75)))
        ctx.fill(dim, with: .color(.white.opacity(0.35)))
        func hills(_ base: Double, _ amp: Double, _ col: Color, _ seed: UInt64, _ freq: Double) {
            var r = SeededRandom(seed)
            let ph = (0..<3).map { _ in r.r(0, 6.28) }
            var p = Path()
            p.move(to: CGPoint(x: 0, y: h))
            var x = 0.0
            while x <= w + 8 {
                let u = x / w
                let y = base + amp * (0.5 * sin(u * freq + ph[0]) + 0.3 * sin(u * freq * 2.3 + ph[1]) + 0.2 * sin(u * freq * 5.1 + ph[2]))
                p.addLine(to: CGPoint(x: x, y: y * h))
                x += 6
            }
            p.addLine(to: CGPoint(x: w, y: h)); p.closeSubpath()
            ctx.fill(p, with: .color(col))
        }
        hills(0.765, 0.025, Color(red: 0.20, green: 0.16, blue: 0.29), 11, 5)
        // mist lying between the hills, drifting slowly
        let drift = sin(t * 0.05) * 0.04 * w
        ctx.fill(Path(CGRect(x: -0.1 * w + drift, y: 0.755 * h, width: 1.2 * w, height: 0.07 * h)),
                 with: .linearGradient(Gradient(colors: [Color(red: 0.75, green: 0.62, blue: 0.75).opacity(0), Color(red: 0.75, green: 0.62, blue: 0.75).opacity(0.22),
                                                         Color(red: 0.75, green: 0.62, blue: 0.75).opacity(0)]),
                                       startPoint: CGPoint(x: 0, y: 0.755 * h), endPoint: CGPoint(x: 0, y: 0.825 * h)))
        hills(0.805, 0.018, Color(red: 0.12, green: 0.10, blue: 0.17), 23, 7)
        // the meadow
        let gy = 0.835
        ctx.fill(Path(CGRect(x: 0, y: gy * h, width: w, height: h * (1 - gy))),
                 with: .linearGradient(Gradient(colors: [Color(red: 0.07, green: 0.094, blue: 0.10), Color(red: 0.04, green: 0.055, blue: 0.06)]),
                                       startPoint: CGPoint(x: 0, y: gy * h), endPoint: CGPoint(x: 0, y: h)))
        var rr = SeededRandom(77)
        var blades = [Path(), Path(), Path()]
        for _ in 0..<700 {
            let x = rr.next() * w
            let y = h * (gy + 0.002 + pow(rr.next(), 2) * 0.16)
            let bh = h * rr.r(0.006, 0.02) * (0.6 + 2 * (y / h - gy))
            let lean = rr.r(-0.4, 0.4) + 0.08 * sin(t * 0.7 + x * 0.02)
            let k = min(2, Int(rr.next() * 3))
            blades[k].move(to: CGPoint(x: x, y: y)); blades[k].addLine(to: CGPoint(x: x + lean * bh, y: y - bh))
        }
        for k in 0..<3 {
            let v = 0.10 + 0.06 * Double(k)
            ctx.stroke(blades[k], with: .color(Color(red: v, green: v + 0.05, blue: v + 0.025).opacity(0.85)), lineWidth: 1)
        }
        // ground mist
        ctx.fill(Path(CGRect(x: 0, y: (gy - 0.01) * h, width: w, height: 0.06 * h)),
                 with: .linearGradient(Gradient(colors: [Color(red: 0.55, green: 0.48, blue: 0.62).opacity(0.0), Color(red: 0.55, green: 0.48, blue: 0.62).opacity(0.14),
                                                         Color(red: 0.55, green: 0.48, blue: 0.62).opacity(0)]),
                                       startPoint: CGPoint(x: 0, y: (gy - 0.01) * h), endPoint: CGPoint(x: 0, y: (gy + 0.05) * h)))
        guard fireflies else { return }
        var fr = SeededRandom(91)
        for i in 0..<16 {
            let x = (fr.next() * 0.9 + 0.05) * w + sin(t * 0.3 + Double(i)) * 20
            let y = (0.45 + fr.next() * 0.4) * h + cos(t * 0.25 + Double(i) * 1.7) * 14
            let a = 0.5 + 0.5 * sin(t * 1.3 + Double(i) * 2.1)
            ctx.fill(Path(ellipseIn: CGRect(x: x - 9, y: y - 9, width: 18, height: 18)),
                     with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.9, blue: 0.55).opacity(0.35 * a), .clear]),
                                           center: CGPoint(x: x, y: y), startRadius: 0, endRadius: 9))
            ctx.fill(Path(ellipseIn: CGRect(x: x - 1.6, y: y - 1.6, width: 3.2, height: 3.2)), with: .color(Color(red: 1, green: 0.96, blue: 0.78).opacity(0.9 * a)))
        }
    }
}

/// Clusters of leaves or blossoms, painted once in code and reused: each is a loose clump lit
/// from the upper left, its lower right in shade. A darker set sits behind the tree.
enum LeafSprites {
    enum Kind: String { case base, autumn, snow }
    private static var cache: [String: UIImage] = [:]

    static func image(palette: TreePalette, overlay: TreeOverlay, variant v: Int, back: Bool, kind: Kind) -> UIImage {
        let key = "\(palette.rawValue)-\(overlay.rawValue)-\(v)-\(back)-\(kind.rawValue)"
        if let i = cache[key] { return i }
        let img = make(palette: palette, overlay: overlay, variant: v, back: back, kind: kind)
        cache[key] = img
        return img
    }

    private static func make(palette: TreePalette, overlay: TreeOverlay, variant v: Int, back: Bool, kind: Kind) -> UIImage {
        let px = 160.0
        var rng = SeededRandom(UInt64(1000 + v * 17 + (overlay == .blossoms ? 7 : 0)))
        let pal = kind == .autumn ? TreePalette.autumn : palette
        let cols = overlay == .blossoms ? pal.blossoms : pal.leaves
        let n = overlay == .leaves ? 70 : 56
        struct Item { let y: Double; let x: Double; let cr: Double; let ang: Double; let sz: Double }
        var items: [Item] = []
        for _ in 0..<n {
            let lobe = Double(Int(rng.next() * 3)), la = lobe * 2.1 + Double(v)
            let cx = 0.5 + 0.16 * cos(la) * rng.r(0.4, 1), cy = 0.52 + 0.12 * sin(la) * rng.r(0.4, 1)
            let x = cx + rng.r(-1, 1) * 0.20, y = cy + rng.r(-1, 1) * 0.17
            items.append(Item(y: y, x: x, cr: rng.next(), ang: rng.r(0, 6.28), sz: rng.r(0.75, 1.15)))
        }
        items.sort { $0.y < $1.y }
        return UIGraphicsImageRenderer(size: CGSize(width: px, height: px)).image { rc in
            let c = rc.cgContext
            for it in items {
                let lx = it.x - 0.5, ly = it.y - 0.52
                var l = 0.5 + 1.6 * -(lx * FractalTree.light.0 + ly * FractalTree.light.1)
                l = max(0.35, min(1.25, l)) * (0.85 + 0.3 * it.cr)
                if back { l *= 0.72 }
                let col = cols[Int(it.cr * Double(cols.count)) % cols.count]
                var r = col.0 * l, g = col.1 * l, b = col.2 * l
                if back { r = r * 0.8 + 0.02; g = g * 0.8 + 0.02; b = b * 0.8 + 0.036 }
                if kind == .snow {
                    if ly > 0.02 { continue }
                    let k = 0.8 + 0.3 * it.cr
                    r = 0.95 * k; g = 0.97 * k; b = 1.0 * k
                }
                let fill = UIColor(red: min(1, r), green: min(1, g), blue: min(1, b), alpha: 0.94)
                let rad = px * 0.055 * it.sz
                let X = it.x * px, Y = it.y * px
                if overlay == .leaves {
                    let lh = rad * 1.5, wh = rad * 0.7
                    let path = UIBezierPath()
                    for k in 0..<12 {
                        let th = Double(k) / 12 * 2 * Double.pi
                        let u = cos(th) * lh, vv = sin(th) * wh * (1 - 0.35 * cos(th))
                        let p = CGPoint(x: X + u * cos(it.ang) - vv * sin(it.ang), y: Y + u * sin(it.ang) + vv * cos(it.ang))
                        if k == 0 { path.move(to: p) } else { path.addLine(to: p) }
                    }
                    path.close()
                    fill.setFill(); path.fill()
                    let vein = UIBezierPath()
                    vein.move(to: CGPoint(x: X - cos(it.ang) * lh * 0.8, y: Y - sin(it.ang) * lh * 0.8))
                    vein.addLine(to: CGPoint(x: X + cos(it.ang) * lh * 0.8, y: Y + sin(it.ang) * lh * 0.8))
                    UIColor(red: min(1, r * 1.25), green: min(1, g * 1.25), blue: min(1, b * 1.25), alpha: 0.47).setStroke()
                    vein.lineWidth = 1; vein.stroke()
                } else {
                    let pr = rad * 0.95
                    fill.setFill()
                    for p5 in 0..<5 {
                        let th = Double(p5) / 5 * 2 * Double.pi + it.ang
                        c.fillEllipse(in: CGRect(x: X + cos(th) * pr * 0.85 - pr, y: Y + sin(th) * pr * 0.85 - pr, width: pr * 2, height: pr * 2))
                    }
                    if kind != .snow {
                        (back ? UIColor(red: 0.67, green: 0.55, blue: 0.39, alpha: 1) : UIColor(red: 1, green: 0.86, blue: 0.55, alpha: 1)).setFill()
                        c.fillEllipse(in: CGRect(x: X - pr * 0.4, y: Y - pr * 0.4, width: pr * 0.8, height: pr * 0.8))
                    }
                }
            }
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
                FractalTree.drawSetting(&ctx, size: size, t: t)
                tree.draw(&ctx, origin: CGPoint(x: w / 2, y: h * 0.86), scale: h * 0.22 * pow(0.74 / style.ratio, 0.6), bounds: size,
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
