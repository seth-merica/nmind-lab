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
    var rootReach = 1.0          // 0 to 1: how far the roots have spread
    var size = 1.0               // 0 to 1: the whole tree's size, from a seedling to fully grown
    var fullness = 1.0           // how full the crown's leaf clusters are (the Grove fills them out)
}

/// The Grove's trees, one for each game, each a species you'd know at a glance.
enum TreeSpecies: String, CaseIterable {
    case redwood, dragon, cherry, maple, fig

    enum Form { case cone, fork, spread }
    enum Foliage { case spray, rosette, blossom, palm, ellipse }
    typealias RGB = TreePalette.RGB

    var name: String {
        switch self {
        case .redwood: return "Coast redwood"
        case .dragon: return "Dragon blood tree"
        case .cherry: return "Flowering cherry"
        case .maple: return "Japanese maple"
        case .fig: return "Moreton Bay fig"
        }
    }
    var home: String {
        switch self {
        case .redwood: return "Big Sur, California"
        case .dragon: return "Socotra, Yemen"
        case .cherry: return "Kyoto, Japan"
        case .maple: return "A Japanese garden"
        case .fig: return "Sydney, Australia"
        }
    }
    var form: Form {
        switch self {
        case .redwood: return .cone
        case .dragon: return .fork
        default: return .spread
        }
    }
    var foliage: Foliage {
        switch self {
        case .redwood: return .spray
        case .dragon: return .rosette
        case .cherry: return .blossom
        case .maple: return .palm
        case .fig: return .ellipse
        }
    }
    var bark: RGB {
        switch self {
        case .redwood: return (0.36, 0.17, 0.11)
        case .dragon: return (0.50, 0.47, 0.42)
        case .cherry: return (0.20, 0.15, 0.15)
        case .maple: return (0.24, 0.17, 0.15)
        case .fig: return (0.38, 0.35, 0.32)
        }
    }
    var barkLit: RGB {
        switch self {
        case .redwood: return (0.70, 0.40, 0.28)
        case .dragon: return (0.80, 0.76, 0.68)
        case .cherry: return (0.48, 0.40, 0.40)
        case .maple: return (0.55, 0.42, 0.38)
        case .fig: return (0.70, 0.66, 0.60)
        }
    }
    /// leaf (or blossom) colors; the cherry and the maple take the player's palette
    func leaves(_ p: TreePalette, overlay: TreeOverlay) -> [RGB] {
        switch self {
        case .redwood: return [(0.10, 0.27, 0.17), (0.16, 0.35, 0.20), (0.22, 0.42, 0.24)]
        case .dragon: return [(0.30, 0.45, 0.30), (0.40, 0.55, 0.34), (0.24, 0.38, 0.27)]
        case .fig: return [(0.10, 0.30, 0.14), (0.14, 0.38, 0.18), (0.20, 0.44, 0.20)]
        case .cherry:
            if overlay == .leaves { return [(0.30, 0.52, 0.24), (0.42, 0.62, 0.30), (0.24, 0.44, 0.20)] }
            return p.blossoms
        case .maple:
            switch p {
            case .sakura: return [(0.88, 0.18, 0.12), (0.96, 0.34, 0.16), (0.76, 0.12, 0.12)]
            case .emerald: return [(0.32, 0.58, 0.22), (0.44, 0.68, 0.26), (0.26, 0.48, 0.18)]
            case .autumn: return [(0.95, 0.45, 0.10), (0.98, 0.65, 0.15), (0.85, 0.28, 0.08)]
            case .moonlight: return [(0.42, 0.10, 0.22), (0.52, 0.14, 0.28), (0.34, 0.08, 0.18)]
            }
        }
    }
    /// the maple's autumn blaze, for Four Seasons
    static let mapleAutumn: [RGB] = [(0.92, 0.30, 0.08), (0.98, 0.55, 0.12), (0.80, 0.16, 0.10)]
    var trunkWidth: Double {
        switch self {
        case .redwood: return 1.0
        case .dragon: return 1.15
        case .cherry: return 0.9
        case .maple: return 0.7
        case .fig: return 1.6
        }
    }
    var angle: Double {      // degrees, before the player's own angle changes it
        switch self {
        case .cherry: return 32
        case .maple: return 52
        case .fig: return 42
        default: return 24
        }
    }
    var trunkLength: Double {
        switch self {
        case .cherry: return 0.62
        case .maple: return 0.32
        case .fig: return 0.42
        default: return 0.78
        }
    }
    var tropism: Double {
        switch self {
        case .redwood: return 0
        case .dragon: return 0.10
        case .cherry: return 0.04
        case .maple: return 0.015
        case .fig: return -0.02
        }
    }
    var stems: Int { self == .maple ? 3 : 1 }
    /// where the ground is, as a fraction of the screen's height
    var groundY: Double {
        switch self {
        case .redwood: return 0.90
        case .dragon: return 0.88
        case .cherry: return 0.93
        case .maple: return 0.90
        case .fig: return 0.88
        }
    }
    var clusterUnit: Double {
        switch self {
        case .redwood: return 0.15
        case .dragon: return 0.30
        case .cherry: return 0.42
        case .maple: return 0.40
        case .fig: return 0.46
        }
    }
    /// the most of the screen's height one trunk length may take
    var maxScale: Double { self == .redwood ? 0.42 : 0.30 }
    /// roots: which way each runs and how far
    var roots: [(Double, Double)] {
        switch self {
        case .fig: return [(-1, 1.0), (-0.7, 0.7), (-0.35, 0.5), (0.3, 0.55), (0.65, 0.8), (1, 1.1)]
        case .redwood: return [(-1, 0.5), (-0.4, 0.35), (0.4, 0.35), (1, 0.5)]
        case .dragon: return [(-1, 0.4), (1, 0.4)]
        case .cherry: return [(-1, 0.7), (-0.4, 0.4), (0.5, 0.5), (1, 0.7)]
        case .maple: return [(-1, 0.6), (0.4, 0.4), (1, 0.6)]
        }
    }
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
    private(set) var species: TreeSpecies
    private(set) var branches: [Branch] = []
    private(set) var clusters: [Cluster] = []
    /// branch ends on screen from the last draw, for games that need them
    private(set) var ends: [CGPoint] = []
    private(set) var tips: [Int] = []
    /// root tips and the trunk's foot on screen from the last draw
    private(set) var rootEnds: [CGPoint] = []
    private(set) var foot = CGPoint.zero
    /// the trunk length in points, as last drawn
    private(set) var lastScale = 100.0
    /// how far `grow` runs before the tree is fully grown
    private(set) var fullGrow = 10.0
    private var maxDepth = 9
    /// the crown's reach when fully grown, in trunk lengths: to the side, and up
    private var reachX = 1.0, reachUp = 2.0
    private var clusterR = 0.1
    /// runs of limbs that carry on from one to the next, drawn as one smooth curve each
    private var chains: [[Int]] = []

    /// light falls from the upper left
    static let light = (-0.62, -0.78)

    init(_ style: TreeStyle, species: TreeSpecies = .cherry) {
        self.style = style
        self.species = species
        generate()
    }

    func update(_ s: TreeStyle, species sp: TreeSpecies? = nil) {
        let newSpecies = sp ?? species
        guard s != style || newSpecies != species else { return }
        style = s
        species = newSpecies
        generate()
    }

    private func add(_ parent: Int, _ d: Int, _ rel: Double, _ zrel: Double, _ length: Double, _ w0: Double, _ w1: Double,
                     _ rng: inout SeededRandom, tip: Bool = false) -> Int {
        let b = Branch(parent: parent, depth: d, rel: rel, zrel: zrel, length: length, width0: w0, width1: w1,
                       bend: rng.r(-1, 1), phase: rng.r(0, 6.28), tip: tip)
        branches.append(b)
        return branches.count - 1
    }

    /// The tree's shape, by species. The player's angle, depth and length change it from there.
    private func generate() {
        var rng = SeededRandom(style.seed)
        branches = []
        let am = style.angle / 24, rm = style.ratio / 0.74, dd = style.depth - 9
        switch species.form {
        case .cone:
            // the redwood: one straight trunk to the top, with short limbs all the way up that
            // droop and then turn up at their ends, longest low down
            let n = max(12, 18 + 2 * dd)
            let height = 1.9 * rm
            var prev = -1, w = 1.0
            for k in 0..<n {
                let d = k * 10 / n
                let i = add(prev, d, rng.r(-0.03, 0.03), 0, height / Double(n), w, w * 0.93, &rng)
                w *= 0.93
                prev = i
                let h = Double(k) / Double(n)
                if h < 0.30 { continue }
                for side in [-1.0, 1.0] {
                    if rng.next() < 0.18 { continue }
                    let L = (0.06 + 0.42 * pow(1 - h, 1.1)) * rng.r(0.8, 1.15)
                    let rel = side * (Double.pi / 2 + rng.r(0.10, 0.40) * am)
                    let z = rng.r(-0.9, 0.9)
                    var p = i, lw = w * 0.18
                    let pieces: [(Double, Double)] = [(0.40, 0), (0.35, -side * 0.12), (0.25, -side * 0.28)]
                    for (m, piece) in pieces.enumerated() {
                        let j = add(p, min(9, d + 1 + m), m == 0 ? rel : piece.1, m == 0 ? z : 0, L * piece.0, lw, lw * 0.7, &rng, tip: m == 2)
                        lw *= 0.7
                        p = j
                    }
                }
            }
        case .fork:
            // the dragon blood tree: a thick trunk, then branches that split in two again and
            // again, all rising, so their tips meet in a flat umbrella
            let levels = max(4, min(7, 6 + dd / 2))
            let a = 21 * Double.pi / 180 * am
            func grow(_ parent: Int, _ d: Int, _ rel: Double, _ z: Double, _ L: Double, _ w: Double) {
                let i = add(parent, d, rel, z, L, w, w * 0.86, &rng, tip: d >= levels)
                if d >= levels { return }
                for side in [-1.0, 1.0] {
                    let flip: Double = d % 2 == 1 ? 1 : -1
                    grow(i, d + 1, side * a * rng.r(0.8, 1.2), side * rng.r(0.3, 0.8) * flip, L * 0.74 * rm * rng.r(0.92, 1.06), w * 0.74)
                }
            }
            grow(-1, 0, rng.r(-0.03, 0.03), 0, 0.62, 1.0)
        case .spread:
            // a leader that carries on and one or two side limbs at each split
            let a = species.angle * Double.pi / 180 * am
            let ratio = 0.74 * rm
            let D = style.depth
            func grow(_ parent: Int, _ d: Int, _ rel: Double, _ z: Double, _ L: Double, _ w: Double) {
                let i = add(parent, d, rel, z, L, w, w * 0.80, &rng)
                if d >= D { branches[i].tip = true; return }
                if d >= D - 3 && rng.next() < 0.14 { branches[i].tip = true; return }
                let side: Double = rng.next() < 0.5 ? -1 : 1
                let leadRel = side * a * rng.r(0.25, 0.55), leadZ = rng.r(-0.4, 0.4), leadLen = L * ratio * rng.r(0.92, 1.08)
                grow(i, d + 1, leadRel, leadZ, leadLen, w * 0.80)
                let sideRel = -side * a * rng.r(0.95, 1.45), sideZ = rng.r(-0.9, 0.9), sideLen = L * ratio * rng.r(0.82, 1.0)
                grow(i, d + 1, sideRel, sideZ, sideLen, w * 0.66)
                if d >= 1 && d < D - 1 && rng.next() < 0.30 {
                    let thirdRel = side * a * rng.r(1.0, 1.5), thirdZ = rng.r(-0.9, 0.9), thirdLen = L * ratio * rng.r(0.60, 0.85)
                    grow(i, d + 1, thirdRel, thirdZ, thirdLen, w * 0.55)
                }
            }
            if species.stems > 1 {
                // several stems from low down, as a garden maple grows
                let i = add(-1, 0, 0, 0, species.trunkLength, 1.0, 0.85, &rng)
                for k in 0..<species.stems {
                    let rel = (Double(k) - Double(species.stems - 1) / 2) * 0.42 * am + rng.r(-0.08, 0.08)
                    grow(i, 1, rel, rng.r(-0.6, 0.6), 0.62 * rng.r(0.9, 1.1), 0.62)
                }
            } else {
                grow(-1, 0, rng.r(-0.06, 0.06), 0, species.trunkLength, 1.0)
            }
        }
        maxDepth = max(1, branches.map { $0.depth }.max() ?? 1)
        fullGrow = Double(maxDepth + 1)
        tips = branches.indices.filter { branches[$0].tip }
        // chains: each limb carries on into its widest child, if that child is nearly as wide,
        // so a trunk or a long limb is drawn as one smooth curve and not straight pieces
        let n = branches.count
        var kids = [[Int]](repeating: [], count: n)
        for (i, b) in branches.enumerated() where b.parent >= 0 { kids[b.parent].append(i) }
        var leader = [Int](repeating: -1, count: n)
        for i in 0..<n {
            if let best = kids[i].max(by: { branches[$0].width0 < branches[$1].width0 }),
               branches[best].width0 >= branches[i].width1 * 0.72 { leader[i] = best }
        }
        chains = []
        for i in 0..<n where branches[i].parent < 0 || leader[branches[i].parent] != i {
            var c = [i], j = i
            while leader[j] >= 0 { j = leader[j]; c.append(j) }
            chains.append(c)
        }
        // clusters of leaves, sprays or blossoms
        var lr = SeededRandom(1234 &+ style.seed)
        clusters = []
        for (i, b) in branches.enumerated() {
            let ok: Bool
            switch species.form {
            case .cone: ok = b.parent >= 0 && b.width0 < 0.3
            case .fork: ok = b.tip
            case .spread: ok = b.tip || b.depth >= maxDepth - 2 || (species == .maple && b.depth >= maxDepth - 3)
            }
            if ok {
                clusters.append(Cluster(branch: i, dx: lr.r(-0.3, 0.3), dy: lr.r(-0.45, 0.05), size: lr.r(0.8, 1.25),
                                        variant: Int(lr.next() * 4) % 4, rot: lr.r(-0.5, 0.5), h: lr.next()))
            }
        }
        clusterR = species.form == .spread ? species.clusterUnit / sqrt(max(1, Double(clusters.count)) / 40) : species.clusterUnit
        // how far the grown crown reaches, so it can be fitted on the screen
        let L = layout(origin: .zero, scale: 1, look: TreeLook(grow: fullGrow, wind: 0), t: 0)
        var rx = 0.1, up = 0.1
        for e in L.e { rx = max(rx, abs(Double(e.x))); up = max(up, -Double(e.y)) }
        reachX = rx + clusterR * 1.1
        reachUp = up + clusterR
    }

    /// The trunk length in points that fits the grown tree in `bounds` above `origin`.
    func fittedScale(origin: CGPoint, bounds: CGSize) -> Double {
        let w = Double(bounds.width), h = Double(bounds.height)
        return max(1, min(species.maxScale * h, 0.46 * w / reachX, (Double(origin.y) - 0.05 * h) / reachUp))
    }

    struct Layout {
        var s: [CGPoint], e: [CGPoint], c: [CGPoint]
        var a: [Double], f: [Double], z: [Double], w0: [Double], w1: [Double]
    }

    /// Lays the tree out from its base at `origin`, `scale` points for one trunk length.
    private func layout(origin: CGPoint, scale: Double, look: TreeLook, t: Double) -> Layout {
        let n = branches.count, maxD = Double(maxDepth)
        var L = Layout(s: [CGPoint](repeating: .zero, count: n), e: [CGPoint](repeating: .zero, count: n), c: [CGPoint](repeating: .zero, count: n),
                       a: [Double](repeating: 0, count: n), f: [Double](repeating: 0, count: n), z: [Double](repeating: 0, count: n),
                       w0: [Double](repeating: 0, count: n), w1: [Double](repeating: 0, count: n))
        let wf = cl(look.grow / (maxD + 1))
        let wScale = scale * 0.075 * species.trunkWidth * (0.35 + 0.65 * wf)
        let trop = species.tropism
        let cone = species.form == .cone
        for i in 0..<n {
            let b = branches[i]
            let d = Double(b.depth)
            let sway1: Double = look.wind * (0.012 + 0.05 * d / maxD) * sin(t * 0.9 + b.phase + d * 0.4)
            let sway2: Double = look.wind * 0.03 * (d / maxD) * sin(t * 0.37)
            let stiff: Double = cone && b.width0 > 0.3 ? 0.4 : 1
            var a0 = -Double.pi / 2, s = origin, fp = 1.0, z0 = 0.0
            if b.parent >= 0 { a0 = L.a[b.parent]; s = L.e[b.parent]; fp = L.f[b.parent]; z0 = L.z[b.parent] }
            var a = a0 + b.rel + (sway1 + sway2) * stiff
            if b.depth > 0 { a += trop * (-Double.pi / 2 - a) }
            var f = fp >= 1 ? cl(look.grow - d) : 0
            f = f * f * (3 - 2 * f)
            let fore = sqrt(1 - 0.45 * b.zrel * b.zrel)     // a limb toward or away from you looks shorter
            let len = b.length * scale * f * fore
            let e = CGPoint(x: Double(s.x) + len * cos(a), y: Double(s.y) + len * sin(a))
            let nx = -sin(a), ny = cos(a)
            let k = b.bend * len * (0.10 + 0.08 * d / maxD) * (cone ? 0.3 : 1)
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

    /// Draws the tree, its shadow and roots, and its foliage, fitted inside `bounds` with its foot
    /// at `origin`.
    func draw(_ ctx: inout GraphicsContext, origin: CGPoint, bounds: CGSize, look: TreeLook, t: Double) {
        let scale = fittedScale(origin: origin, bounds: bounds) * max(0.02, look.size)
        lastScale = scale
        let L = layout(origin: origin, scale: scale, look: look, t: t)
        ends = L.e
        foot = origin
        let pal = look.palette ?? style.palette
        let ox = Double(origin.x), oy = Double(origin.y)
        func color(_ c: TreePalette.RGB, _ k: Double = 1, _ a: Double = 1) -> Color {
            Color(red: min(1, c.0 * k), green: min(1, c.1 * k), blue: min(1, c.2 * k)).opacity(a)
        }
        // a soft shadow on the ground, wider as the crown fills
        let wf = cl(look.grow / fullGrow)
        let sw = scale * (species.form == .cone ? 0.5 : 1.2) * (0.3 + 0.7 * wf)
        ctx.fill(Path(ellipseIn: CGRect(x: ox - sw, y: oy - scale * 0.03, width: sw * 2, height: scale * 0.10)),
                 with: .radialGradient(Gradient(colors: [Color.black.opacity(0.40), .clear]), center: CGPoint(x: ox, y: oy + scale * 0.02),
                                       startRadius: 0, endRadius: sw))

        let overlay = look.overlay ?? style.overlay
        let showLeaves = overlay != .none && look.leafAmount > 0.01
        let R = scale * clusterR * look.fullness
        if showLeaves { drawClusters(&ctx, L: L, back: true, overlay: overlay, palette: pal, look: look, R: R) }

        // limbs, as smooth curves, from the furthest to the nearest; further ones are hazier
        let shown = chains.filter { L.f[$0[0]] > 0.001 }
        let zOf: ([Int]) -> Double = { c in c.map { L.z[$0] }.reduce(0, +) / Double(c.count) }
        let order = shown.sorted { zOf($0) < zOf($1) }
        var bodies = [Path](repeating: Path(), count: 3), lits = bodies, shades = bodies, marks = bodies, ridges = bodies
        for c in order {
            var pts: [CGPoint] = [L.s[c[0]]], ws: [Double] = [L.w0[c[0]]]
            for i in c {
                guard L.f[i] > 0.001 else { break }
                let w1 = L.w1[i] * L.f[i] + L.w0[i] * (1 - L.f[i])
                pts.append(FractalTree.qpt(L.s[i], L.c[i], L.e[i], 0.5)); ws.append((ws.last! + w1) / 2)
                pts.append(L.e[i]); ws.append(w1)
            }
            guard pts.count >= 3 else { continue }
            let haze = cl(-zOf(c) * 0.8)
            let k = haze > 0.5 ? 0 : (haze > 0.15 ? 1 : 2)
            let isRoot = branches[c[0]].parent < 0
            let samples = FractalTree.strand(&bodies[k], &lits[k], &shades[k], pts: pts, ws: ws,
                                             flare: isRoot ? branches[c[0]].length * scale * 0.22 : 0, bands: ws[0] > 0.8)
            if branches[c[0]].width0 > 0.45 && ws[0] > 2.5 { barkMarks(&marks[k], &ridges[k], samples: samples, seed: c[0]) }
        }
        let bark = species.bark, barkLit = species.barkLit
        // shadows take the cool light of the sky, not black; light wraps softly round each limb
        let sky: TreePalette.RGB = (0.42, 0.52, 0.68)
        let ink: Color = species == .redwood ? Color(red: 0.16, green: 0.05, blue: 0.02) : Color(red: bark.0 * 0.45, green: bark.1 * 0.45, blue: bark.2 * 0.5)
        for k in 0..<3 {
            let haze = [0.75, 0.35, 0.0][k]
            let base: TreePalette.RGB = (bark.0 * (1 - 0.3 * haze), bark.1 * (1 - 0.3 * haze), bark.2 * (1 - 0.3 * haze))
            ctx.fill(bodies[k], with: .color(color(base)))
            let shadeCol: TreePalette.RGB = (bark.0 * 0.5 + sky.0 * 0.32, bark.1 * 0.5 + sky.1 * 0.32, bark.2 * 0.5 + sky.2 * 0.32)
            let body = bodies[k], lit = lits[k], shade = shades[k], mk = marks[k], rd = ridges[k]
            ctx.drawLayer { l in
                l.clip(to: body)
                l.stroke(mk, with: .color(ink.opacity(0.38)), lineWidth: 1)
                l.stroke(rd, with: .color(color(barkLit, 1.1, 0.20)), lineWidth: 0.8)
                l.addFilter(.blur(radius: 1.4))
                l.fill(shade, with: .color(color(shadeCol, 1, 0.62)))
                l.fill(lit, with: .color(color(barkLit, 1, 0.42 * (1 - 0.5 * haze))))
            }
        }
        // roots: the fig's great buttresses, small flares on the others
        rootEnds = []
        if !branches.isEmpty {
            let w = L.w0[0]
            let big = species == .fig
            let reach = look.rootReach
            var body = Path(), lit = Path(), shade = Path()
            for (dx, ln0) in species.roots {
                let ln = ln0 * reach
                let s = CGPoint(x: ox + dx * w * 0.6, y: oy - w * (big ? 1.8 : 0.4))
                let ex: Double = ox + dx * w * (1.6 + (big ? 3.2 : 1.6) * ln)
                let e = CGPoint(x: ex, y: oy + w * 0.15 * ln)
                let c = CGPoint(x: ox + dx * w * (big ? 1.0 : 1.3), y: oy - w * (big ? 0.2 : 0.05))
                FractalTree.limb(&body, &lit, &shade, s: s, c: c, e: e, w0: w * (big ? 0.55 : 0.42), w1: w * 0.06, flare: false, bands: true, steps: 5)
                rootEnds.append(e)
            }
            ctx.fill(body, with: .color(color(bark)))
            let rootShade: TreePalette.RGB = (bark.0 * 0.5 + 0.13, bark.1 * 0.5 + 0.17, bark.2 * 0.5 + 0.22)
            ctx.drawLayer { l in
                l.clip(to: body)
                l.addFilter(.blur(radius: 1.4))
                l.fill(shade, with: .color(color(rootShade, 1, 0.6)))
                l.fill(lit, with: .color(color(barkLit, 1, 0.35)))
            }
        }
        // snow along the tops of the bigger limbs
        if look.snow > 0.01 {
            var sn = Path()
            for i in branches.indices where L.f[i] > 0.5 && branches[i].depth < maxDepth - 1 {
                sn.move(to: CGPoint(x: L.s[i].x, y: Double(L.s[i].y) - L.w0[i] * 0.7))
                sn.addQuadCurve(to: CGPoint(x: L.e[i].x, y: Double(L.e[i].y) - L.w1[i] * 0.7),
                                control: CGPoint(x: L.c[i].x, y: Double(L.c[i].y) - L.w0[i] * 0.7))
            }
            ctx.stroke(sn, with: .color(Color.white.opacity(0.85 * look.snow)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        }
        if showLeaves { drawClusters(&ctx, L: L, back: false, overlay: overlay, palette: pal, look: look, R: R) }
    }

    /// Bark you can tell the species by, following each limb's curve: the redwood's deep, long
    /// furrows, the cherry's horizontal bands, a rough mottle on the others.
    private func barkMarks(_ marks: inout Path, _ ridges: inout Path, samples: [(CGPoint, Double, Double, Double)], seed: Int) {
        var rng = SeededRandom(UInt64(seed) &+ 77)
        switch species {
        case .redwood:
            for _ in 0..<7 {
                let o = rng.r(-0.8, 0.8), o2 = o + rng.r(0.06, 0.12)
                for (j, sm) in samples.enumerated() {
                    let (p, nx, ny, w) = sm
                    let wig = sin(Double(j) * 0.9 + o * 9) * 0.25
                    let q = CGPoint(x: Double(p.x) + nx * w * (o + wig * 0.1), y: Double(p.y) + ny * w * (o + wig * 0.1))
                    let r = CGPoint(x: Double(p.x) + nx * w * o2, y: Double(p.y) + ny * w * o2)
                    if j == 0 { marks.move(to: q); ridges.move(to: r) } else { marks.addLine(to: q); ridges.addLine(to: r) }
                }
            }
        case .cherry:
            for (j, sm) in samples.enumerated() where j % 2 == 1 {
                let (p, nx, ny, w) = sm
                for _ in 0..<2 {
                    let a = rng.r(-0.8, 0.3), len = rng.r(0.25, 0.55)
                    let along = rng.r(-1.5, 1.5)
                    let tx = ny, ty = -nx
                    let px = Double(p.x) + tx * along, py = Double(p.y) + ty * along
                    marks.move(to: CGPoint(x: px + nx * w * a, y: py + ny * w * a))
                    marks.addLine(to: CGPoint(x: px + nx * w * (a + len), y: py + ny * w * (a + len)))
                    ridges.move(to: CGPoint(x: px + nx * w * a + tx, y: py + ny * w * a + ty))
                    ridges.addLine(to: CGPoint(x: px + nx * w * (a + len) + tx, y: py + ny * w * (a + len) + ty))
                }
            }
        default:
            for sm in samples {
                let (p, nx, ny, w) = sm
                for _ in 0..<2 {
                    let a = rng.r(-0.85, 0.85), len = rng.r(2, 5)
                    let tx = ny, ty = -nx
                    let px = Double(p.x) + nx * w * a, py = Double(p.y) + ny * w * a
                    if rng.next() < 0.6 {
                        marks.move(to: CGPoint(x: px, y: py)); marks.addLine(to: CGPoint(x: px + tx * len, y: py + ty * len))
                    } else {
                        ridges.move(to: CGPoint(x: px, y: py)); ridges.addLine(to: CGPoint(x: px + tx * len, y: py + ty * len))
                    }
                }
            }
        }
    }

    /// A smooth limb through `pts` (a Catmull-Rom curve), tapering through `ws`, with its lit and
    /// shaded bands; `flare` widens its foot over that many points of length. Returns its samples:
    /// point, normal and half-width.
    private static func strand(_ body: inout Path, _ lit: inout Path, _ shade: inout Path, pts: [CGPoint], ws: [Double],
                               flare: Double, bands: Bool) -> [(CGPoint, Double, Double, Double)] {
        let n = pts.count
        var sp: [CGPoint] = [], sw: [Double] = []
        let per = 3
        for k in 0..<(n - 1) {
            let p0 = pts[max(0, k - 1)], p1 = pts[k], p2 = pts[k + 1], p3 = pts[min(n - 1, k + 2)]
            for j in 0..<per {
                let t = Double(j) / Double(per), t2 = t * t, t3 = t2 * t
                let ax: Double = 2 * Double(p1.x) + (Double(p2.x) - Double(p0.x)) * t
                let bx: Double = (2 * Double(p0.x) - 5 * Double(p1.x) + 4 * Double(p2.x) - Double(p3.x)) * t2
                let cx: Double = (3 * Double(p1.x) - Double(p0.x) - 3 * Double(p2.x) + Double(p3.x)) * t3
                let ay: Double = 2 * Double(p1.y) + (Double(p2.y) - Double(p0.y)) * t
                let by: Double = (2 * Double(p0.y) - 5 * Double(p1.y) + 4 * Double(p2.y) - Double(p3.y)) * t2
                let cy: Double = (3 * Double(p1.y) - Double(p0.y) - 3 * Double(p2.y) + Double(p3.y)) * t3
                sp.append(CGPoint(x: 0.5 * (ax + bx + cx), y: 0.5 * (ay + by + cy)))
                sw.append(ws[k] + (ws[k + 1] - ws[k]) * t)
            }
        }
        sp.append(pts[n - 1]); sw.append(ws[n - 1])
        var out: [(CGPoint, Double, Double, Double)] = []
        var left: [CGPoint] = [], right: [CGPoint] = []
        var litA: [CGPoint] = [], litB: [CGPoint] = [], shA: [CGPoint] = [], shB: [CGPoint] = []
        var dist = 0.0
        for j in 0..<sp.count {
            let a = sp[max(0, j - 1)], b = sp[min(sp.count - 1, j + 1)]
            let dx = Double(b.x - a.x), dy = Double(b.y - a.y)
            let l = max(1e-9, hypot(dx, dy))
            let nx = -dy / l, ny = dx / l
            if j > 0 { dist += hypot(Double(sp[j].x - sp[j - 1].x), Double(sp[j].y - sp[j - 1].y)) }
            var w = sw[j]
            if flare > 0 { w *= 1 + 0.55 * pow(max(0, 1 - dist / flare), 2) }
            let side: Double = nx * light.0 + ny * light.1 > 0 ? 1 : -1
            let px = Double(sp[j].x), py = Double(sp[j].y)
            left.append(CGPoint(x: px + nx * w, y: py + ny * w))
            right.append(CGPoint(x: px - nx * w, y: py - ny * w))
            if bands {
                litA.append(CGPoint(x: px + side * nx * w * 1.05, y: py + side * ny * w * 1.05))
                litB.append(CGPoint(x: px + side * nx * w * 0.05, y: py + side * ny * w * 0.05))
                shA.append(CGPoint(x: px - side * nx * w * 1.05, y: py - side * ny * w * 1.05))
                shB.append(CGPoint(x: px - side * nx * w * 0.30, y: py - side * ny * w * 0.30))
            }
            out.append((sp[j], nx, ny, w))
        }
        body.addLines(left + right.reversed()); body.closeSubpath()
        let e = sp[sp.count - 1], we = sw[sw.count - 1]
        body.addEllipse(in: CGRect(x: Double(e.x) - we, y: Double(e.y) - we, width: we * 2, height: we * 2))
        if bands {
            lit.addLines(litA + litB.reversed()); lit.closeSubpath()
            shade.addLines(shA + shB.reversed()); shade.closeSubpath()
        }
        return out
    }

    private func drawClusters(_ ctx: inout GraphicsContext, L: Layout, back: Bool, overlay: TreeOverlay, palette: TreePalette, look: TreeLook, R: Double) {
        var resolved: [String: GraphicsContext.ResolvedImage] = [:]
        let sp = species
        func sprite(_ v: Int, _ kind: LeafSprites.Kind) -> GraphicsContext.ResolvedImage {
            let key = "\(v)-\(kind.rawValue)"
            if let r = resolved[key] { return r }
            let img = LeafSprites.image(species: sp, palette: palette, overlay: overlay, variant: v, back: back, kind: kind)
            let r = ctx.resolve(Image(uiImage: img))
            resolved[key] = r
            return r
        }
        let squash: Double = sp == .maple ? 0.75 : 1
        let turn: Double = sp.form == .spread ? 1 : 0.3
        for c in clusters {
            // on a young tree the leaves sit on the furthest twig grown so far, fewer the further back
            var b = c.branch, back2 = 0
            while L.f[b] <= 0.5 && branches[b].parent >= 0 && back2 < 6 { b = branches[b].parent; back2 += 1 }
            let thin = pow(0.55, Double(back2))
            guard L.f[b] > 0.5, c.h < look.leafAmount * thin, (L.z[b] < 0) == back else { continue }
            let e = L.e[b]
            let r = R * c.size
            let size = r * 2.4
            let cx = Double(e.x) + c.dx * r, cy = Double(e.y) + c.dy * r
            var g = ctx
            g.translateBy(x: cx, y: cy)
            g.rotate(by: .radians(c.rot * turn))
            let rect = CGRect(x: -size / 2, y: -size * squash / 2, width: size, height: size * squash)
            g.draw(sprite(c.variant, .base), in: rect)
            if look.autumn > 0.01 && sp == .maple {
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
}

/// Foliage, painted once in code and reused: redwood sprays, the dragon blood tree's stiff
/// rosettes, cherry blossoms, maple's star-shaped leaves and the fig's glossy oval ones. Each
/// clump is lit from the upper left, its lower right in shade; a darker set sits behind the tree.
enum LeafSprites {
    enum Kind: String { case base, autumn, snow }
    private struct LeafItem { let y: Double; let x: Double; let cr: Double; let ang: Double; let sz: Double }
    private static var cache: [String: UIImage] = [:]

    static func image(species: TreeSpecies, palette: TreePalette, overlay: TreeOverlay, variant v: Int, back: Bool, kind: Kind) -> UIImage {
        let key = "\(species.rawValue)-\(palette.rawValue)-\(overlay.rawValue)-\(v)-\(back)-\(kind.rawValue)"
        if let i = cache[key] { return i }
        let img = make(species: species, palette: palette, overlay: overlay, variant: v, back: back, kind: kind)
        cache[key] = img
        return img
    }

    private static func make(species: TreeSpecies, palette: TreePalette, overlay: TreeOverlay, variant v: Int, back: Bool, kind: Kind) -> UIImage {
        let px = 160.0
        var rng = SeededRandom(UInt64(1000 + v * 17 + species.rawValue.count))
        let cols: [TreePalette.RGB] = kind == .autumn ? TreeSpecies.mapleAutumn : species.leaves(palette, overlay: overlay)
        func shade(_ x: Double, _ y: Double, _ cr: Double) -> Double {
            let lx = x - 0.5, ly = y - 0.52
            let raw: Double = 0.5 + 1.6 * -(lx * FractalTree.light.0 + ly * FractalTree.light.1)
            return max(0.35, min(1.25, raw)) * (0.85 + 0.3 * cr) * (back ? 0.72 : 1)
        }
        let tone = [0.92, 1.0, 1.06, 0.97][v % 4], warm = [-0.03, 0.0, 0.04, 0.015][v % 4]
        let glows = species.foliage != .blossom
        func uiColor(_ c: TreePalette.RGB, _ l: Double, y: Double, alpha: Double = 0.94) -> UIColor? {
            var r = (c.0 + warm) * l * tone, g = c.1 * l * tone, b = (c.2 - warm) * l * tone
            if glows && l > 1.0 && !back {
                // sun coming through the leaves at the lit edge of the clump
                let k = min(0.3, (l - 1.0) * 1.2)
                r = r * (1 - k) + 1.0 * k; g = g * (1 - k) + 0.95 * k; b = b * (1 - k) + 0.55 * k
            }
            if back { r = r * 0.8 + 0.02; g = g * 0.8 + 0.02; b = b * 0.8 + 0.036 }
            if kind == .snow {
                if y > 0.52 { return nil }
                r = 0.95; g = 0.97; b = 1.0
            }
            return UIColor(red: min(1, r), green: min(1, g), blue: min(1, b), alpha: alpha)
        }
        return UIGraphicsImageRenderer(size: CGSize(width: px, height: px)).image { rc in
            let ctx = rc.cgContext
            ctx.setLineCap(.round)
            switch species.foliage {
            case .spray:
                // flat, feathery sprays of short needles, drooping
                for _ in 0..<26 {
                    let x0 = rng.r(0.18, 0.82), y0 = rng.r(0.30, 0.62)
                    let ang = rng.r(0.15, 0.75) * (x0 > 0.5 ? 1 : -1) + (x0 > 0.5 ? 0 : Double.pi)
                    let L = px * rng.r(0.18, 0.30), cr = rng.next()
                    guard let col = uiColor(cols[Int(cr * 3) % cols.count], shade(x0, y0, cr), y: y0) else { continue }
                    col.setStroke()
                    let stem = UIBezierPath()
                    for j in 0..<12 {
                        let u = Double(j) / 11
                        let x = x0 * px + cos(ang) * L * u
                        let y = y0 * px + sin(ang) * L * u + L * 0.25 * u * u
                        if j == 0 { stem.move(to: CGPoint(x: x, y: y)) } else { stem.addLine(to: CGPoint(x: x, y: y)) }
                        let nl = px * 0.03 * (1 - 0.5 * u)
                        for s in [-1.0, 1.0] {
                            let na = ang + s * 1.2 + 0.3
                            let needle = UIBezierPath()
                            needle.move(to: CGPoint(x: x, y: y))
                            needle.addLine(to: CGPoint(x: x + cos(na) * nl, y: y + sin(na) * nl + nl * 0.3))
                            needle.lineWidth = 2
                            needle.stroke()
                        }
                    }
                    stem.lineWidth = 2
                    stem.stroke()
                }
            case .rosette:
                // stiff, strap-like leaves fanning up and out from the branch tips
                for _ in 0..<5 {
                    let cx = px * (0.5 + rng.r(-0.22, 0.22)), cy = px * (0.58 + rng.r(-0.06, 0.06))
                    for _ in 0..<26 {
                        let ang = -Double.pi / 2 + rng.r(-1.45, 1.45)
                        let L = px * rng.r(0.16, 0.28), cr = rng.next()
                        let ex = cx + cos(ang) * L
                        let ey = cy + sin(ang) * L * 0.75 + L * 0.10 * abs(cos(ang))
                        let l = shade(ex / px, ey / px, cr) * (0.8 + 0.25 * -sin(ang))
                        guard let col = uiColor(cols[Int(cr * 3) % cols.count], l, y: ey / px, alpha: 0.96) else { continue }
                        col.setStroke()
                        let leaf = UIBezierPath()
                        leaf.move(to: CGPoint(x: cx, y: cy)); leaf.addLine(to: CGPoint(x: ex, y: ey))
                        leaf.lineWidth = max(2, px * 0.022)
                        leaf.stroke()
                    }
                }
            case .palm, .ellipse, .blossom:
                var items: [LeafItem] = []
                let n = species.foliage == .palm ? 46 : (species.foliage == .ellipse ? 60 : 56)
                for _ in 0..<n {
                    var x: Double, y: Double
                    if species.foliage == .palm {
                        x = 0.5 + rng.r(-1, 1) * 0.32; y = 0.55 + rng.r(-1, 1) * 0.16
                    } else {
                        let lobe = Double(Int(rng.next() * 3)), la = lobe * 2.1 + Double(v)
                        x = 0.5 + 0.16 * cos(la) * rng.r(0.4, 1) + rng.r(-1, 1) * 0.2
                        y = 0.52 + 0.12 * sin(la) * rng.r(0.4, 1) + rng.r(-1, 1) * 0.17
                    }
                    items.append(LeafItem(y: y, x: x, cr: rng.next(), ang: rng.r(0, 6.28), sz: rng.r(0.78, 1.15)))
                }
                items.sort { $0.y < $1.y }
                for it in items {
                    guard let col = uiColor(cols[Int(it.cr * 3) % cols.count], shade(it.x, it.y, it.cr), y: it.y) else { continue }
                    let X = it.x * px, Y = it.y * px
                    switch species.foliage {
                    case .palm:
                        // a maple leaf: a star of seven points
                        let r = px * 0.06 * it.sz
                        let path = UIBezierPath()
                        for j in 0..<14 {
                            let th = Double(j) / 14 * 2 * Double.pi + it.ang
                            let rr = r * (j % 2 == 0 ? 1.0 : 0.45)
                            let p = CGPoint(x: X + cos(th) * rr, y: Y + sin(th) * rr)
                            if j == 0 { path.move(to: p) } else { path.addLine(to: p) }
                        }
                        path.close(); col.setFill(); path.fill()
                    case .ellipse:
                        // the fig's big, glossy oval leaf, with a streak of shine
                        let r = px * 0.05 * it.sz
                        let lh = r * 1.7, wh = r * 0.85
                        let path = UIBezierPath()
                        for j in 0..<14 {
                            let th = Double(j) / 14 * 2 * Double.pi
                            let u = cos(th) * lh, vv = sin(th) * wh
                            let p = CGPoint(x: X + u * cos(it.ang) - vv * sin(it.ang), y: Y + u * sin(it.ang) + vv * cos(it.ang))
                            if j == 0 { path.move(to: p) } else { path.addLine(to: p) }
                        }
                        path.close(); col.setFill(); path.fill()
                        if kind != .snow {
                            let hx = X - cos(it.ang) * lh * 0.2, hy = Y - sin(it.ang) * lh * 0.2 - r * 0.2
                            let shine = UIBezierPath()
                            shine.move(to: CGPoint(x: hx - cos(it.ang) * lh * 0.5, y: hy - sin(it.ang) * lh * 0.5))
                            shine.addLine(to: CGPoint(x: hx + cos(it.ang) * lh * 0.3, y: hy + sin(it.ang) * lh * 0.3))
                            UIColor(white: 1, alpha: 0.22).setStroke()
                            shine.lineWidth = 2; shine.stroke()
                        }
                    default:
                        // a blossom of five petals with a warm heart
                        let pr = px * 0.055 * it.sz * 0.95
                        col.setFill()
                        for p5 in 0..<5 {
                            let th = Double(p5) / 5 * 2 * Double.pi + it.ang
                            ctx.fillEllipse(in: CGRect(x: X + cos(th) * pr * 0.85 - pr, y: Y + sin(th) * pr * 0.85 - pr, width: pr * 2, height: pr * 2))
                        }
                        if kind != .snow && overlay != .leaves {
                            (back ? UIColor(red: 0.67, green: 0.55, blue: 0.39, alpha: 1) : UIColor(red: 1, green: 0.86, blue: 0.55, alpha: 1)).setFill()
                            ctx.fillEllipse(in: CGRect(x: X - pr * 0.4, y: Y - pr * 0.4, width: pr * 0.8, height: pr * 0.8))
                        }
                    }
                }
            }
        }
    }
}

/// Each tree's home: drawn behind it each frame.
enum TreeSetting {
    private static func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> Color { Color(red: r, green: g, blue: b).opacity(a) }

    private static func sky(_ ctx: inout GraphicsContext, _ w: Double, _ h: Double, _ stops: [(Double, Color)]) {
        ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)),
                 with: .linearGradient(Gradient(stops: stops.map { .init(color: $0.1, location: $0.0) }),
                                       startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
    }

    private static func hills(_ ctx: inout GraphicsContext, _ w: Double, _ h: Double, base: Double, amp: Double, color: Color, seed: UInt64, freq: Double) {
        var r = SeededRandom(seed)
        let p0 = r.r(0, 6.28), p1 = r.r(0, 6.28), p2 = r.r(0, 6.28)
        var p = Path()
        p.move(to: CGPoint(x: 0, y: h))
        var x = 0.0
        while x <= w + 8 {
            let u = x / w
            let wave: Double = 0.5 * sin(u * freq + p0) + 0.3 * sin(u * freq * 2.3 + p1) + 0.2 * sin(u * freq * 5.1 + p2)
            p.addLine(to: CGPoint(x: x, y: (base + amp * wave) * h))
            x += 6
        }
        p.addLine(to: CGPoint(x: w, y: h)); p.closeSubpath()
        ctx.fill(p, with: .color(color))
    }

    /// season for the maple's garden: 0 spring, 1 summer, 2 autumn, 3 winter
    static func draw(_ ctx: inout GraphicsContext, size: CGSize, t: Double, species: TreeSpecies, season: Double = 1) {
        let w = Double(size.width), h = Double(size.height)
        // a painted backdrop, where one has been added to the app (grove_redwood.png and so on;
        // grove_maple_winter.png for the maple's winter), in place of the drawn one
        let winter = species == .maple && season >= 2.9
        if let art = PlaceArt.image(winter ? "grove_maple_winter" : "grove_\(species.rawValue)") ?? (winter ? PlaceArt.image("grove_maple") : nil) {
            PlaceArt.fill(&ctx, art, in: CGRect(x: 0, y: 0, width: w, height: h))
            return
        }
        var r = SeededRandom(5)
        switch species {
        case .redwood:
            // a coast redwood forest in summer fog: other giants fading back, soft light, ferns
            sky(&ctx, w, h, [(0, rgb(0.42, 0.50, 0.56)), (0.6, rgb(0.66, 0.72, 0.74)), (1, rgb(0.30, 0.34, 0.30))])
            for (layer, spec) in [(0.75, 7, 0.010), (0.55, 6, 0.016), (0.32, 4, 0.024)].enumerated() {
                let fade = spec.0
                let near: Double = 1 - fade
                let trunk = rgb(0.24 * near + 0.67 * fade, 0.20 * near + 0.71 * fade, 0.19 * near + 0.73 * fade)
                let limbs = rgb(0.16 * near + 0.67 * fade, 0.24 * near + 0.71 * fade, 0.18 * near + 0.73 * fade)
                var tp = Path(), lp = Path()
                for _ in 0..<spec.1 {
                    let x = r.next() * w, tw = w * spec.2 * r.r(0.8, 1.3)
                    tp.addLines([CGPoint(x: x - tw * 0.8, y: -10), CGPoint(x: x + tw * 0.8, y: -10), CGPoint(x: x + tw * 1.25, y: h), CGPoint(x: x - tw * 1.25, y: h)])
                    tp.closeSubpath()
                    for _ in 0..<5 {
                        let yy = h * r.r(0, 0.35), ll = w * r.r(0.03, 0.08) * (r.next() < 0.5 ? 1 : -1)
                        lp.addLines([CGPoint(x: x, y: yy), CGPoint(x: x + ll, y: yy + h * 0.02), CGPoint(x: x + ll * 0.9, y: yy + h * 0.035), CGPoint(x: x, y: yy + h * 0.015)])
                        lp.closeSubpath()
                    }
                }
                var g = ctx
                g.addFilter(.blur(radius: Double(2 - layer) * 0.8))
                g.fill(tp, with: .color(trunk))
                g.fill(lp, with: .color(limbs))
                ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)), with: .color(rgb(0.77, 0.81, 0.82, 0.27)))
            }
            var shafts = Path()
            for k in 0..<4 {
                let x = w * (0.15 + 0.22 * Double(k)) + sin(t * 0.04 + Double(k)) * 6
                shafts.addLines([CGPoint(x: x, y: 0), CGPoint(x: x + w * 0.06, y: 0), CGPoint(x: x + w * 0.25, y: h * 0.85), CGPoint(x: x + w * 0.12, y: h * 0.85)])
                shafts.closeSubpath()
            }
            var g = ctx
            g.addFilter(.blur(radius: 10))
            g.fill(shafts, with: .color(rgb(1, 0.97, 0.88, 0.10)))
            let gy = species.groundY - 0.04
            ctx.fill(Path(CGRect(x: 0, y: gy * h, width: w, height: h * (1 - gy))), with: .color(rgb(0.19, 0.20, 0.14)))
            var ferns = Path()
            for _ in 0..<26 {
                let x = r.next() * w, y = h * r.r(gy, 0.98), s = w * r.r(0.03, 0.06)
                for j in 0..<9 {
                    let a = -Double.pi / 2 + Double(j - 4) * 0.33
                    let ex = x + cos(a) * s * 1.6, ey = y + sin(a) * s
                    ferns.move(to: CGPoint(x: x, y: y))
                    ferns.addQuadCurve(to: CGPoint(x: ex, y: ey), control: CGPoint(x: (x + ex) / 2, y: (y + ey) / 2 - s * 0.15))
                }
            }
            ctx.stroke(ferns, with: .color(rgb(0.24, 0.38, 0.20, 0.9)), lineWidth: 1.4)
        case .dragon:
            // Socotra: a limestone plateau under a clear evening, a far mesa, other dragon trees
            sky(&ctx, w, h, [(0, rgb(0.20, 0.30, 0.52)), (0.55, rgb(0.62, 0.62, 0.66)), (0.80, rgb(0.96, 0.72, 0.46)), (1, rgb(0.96, 0.72, 0.46))])
            var mesa = Path()
            mesa.addLines([CGPoint(x: 0, y: h * 0.74), CGPoint(x: w * 0.15, y: h * 0.70), CGPoint(x: w * 0.45, y: h * 0.70), CGPoint(x: w * 0.52, y: h * 0.74),
                           CGPoint(x: w, y: h * 0.75), CGPoint(x: w, y: h), CGPoint(x: 0, y: h)])
            mesa.closeSubpath()
            ctx.fill(mesa, with: .color(rgb(0.59, 0.47, 0.43)))
            hills(&ctx, w, h, base: 0.80, amp: 0.02, color: rgb(0.46, 0.38, 0.31), seed: 31, freq: 6)
            var trunks = Path(), crowns = Path()
            for _ in 0..<4 {
                let x = w * r.r(0.05, 0.95), y = h * r.r(0.75, 0.80), s = w * r.r(0.03, 0.05)
                trunks.addRect(CGRect(x: x - 1, y: y - s * 1.1, width: 2, height: s * 1.1))
                crowns.addEllipse(in: CGRect(x: x - s, y: y - s * 1.6, width: s * 2, height: s * 0.7))
            }
            ctx.fill(trunks, with: .color(rgb(0.31, 0.27, 0.24)))
            ctx.fill(crowns, with: .color(rgb(0.26, 0.31, 0.24)))
            let gy = species.groundY - 0.04
            ctx.fill(Path(CGRect(x: 0, y: gy * h, width: w, height: h * (1 - gy))), with: .color(rgb(0.52, 0.42, 0.34)))
            for _ in 0..<40 {
                let x = r.next() * w, y = h * r.r(gy + 0.005, 1.0)
                let s = w * r.r(0.01, 0.05) * (0.5 + (y / h - gy) * 4)
                let c = r.r(0.59, 0.75)
                ctx.fill(Path(ellipseIn: CGRect(x: x - s, y: y - s * 0.55, width: s * 2, height: s * 0.9)), with: .color(rgb(c, c * 0.86, c * 0.72)))
                ctx.fill(Path(ellipseIn: CGRect(x: x - s * 0.9, y: y - s * 0.6, width: s * 1.3, height: s * 0.5)), with: .color(rgb(min(1, c + 0.12), (c + 0.12) * 0.88, (c + 0.12) * 0.75)))
            }
        case .cherry:
            // a cherry by a still pond in Kyoto at dusk, petals drifting
            sky(&ctx, w, h, [(0, rgb(0.18, 0.20, 0.40)), (0.55, rgb(0.52, 0.46, 0.64)), (0.80, rgb(0.92, 0.70, 0.72)), (1, rgb(0.92, 0.70, 0.72))])
            hills(&ctx, w, h, base: 0.77, amp: 0.02, color: rgb(0.43, 0.38, 0.53), seed: 11, freq: 5)
            hills(&ctx, w, h, base: 0.80, amp: 0.015, color: rgb(0.30, 0.28, 0.39), seed: 23, freq: 7)
            let py = species.groundY - 0.09
            ctx.fill(Path(CGRect(x: 0, y: py * h, width: w, height: 0.06 * h)), with: .color(rgb(0.67, 0.59, 0.71)))
            var ripples = Path()
            for k in 0..<14 {
                let y = h * r.r(py + 0.005, py + 0.055), x = r.next() * w + sin(t * 0.2 + Double(k)) * 4
                ripples.move(to: CGPoint(x: x, y: y)); ripples.addLine(to: CGPoint(x: x + w * r.r(0.05, 0.2), y: y))
            }
            ctx.stroke(ripples, with: .color(rgb(0.86, 0.78, 0.86, 0.35)), lineWidth: 1)
            ctx.fill(Path(CGRect(x: 0, y: (py + 0.06) * h, width: w, height: h)), with: .color(rgb(0.16, 0.18, 0.16)))
            for _ in 0..<10 {
                let x = r.next() * w, y = h * r.r(py + 0.07, 0.99), s = w * r.r(0.02, 0.04)
                ctx.fill(Path(ellipseIn: CGRect(x: x - s, y: y - s * 0.4, width: s * 2, height: s * 0.8)), with: .color(rgb(0.47, 0.46, 0.44)))
            }
            var petals = Path()
            for k in 0..<18 {
                let ph: Double = Double(k) * 1.37
                let across: Double = Double(k) / 18 * 1.2 - 0.1 + 0.05 * sin(t * 0.3 + ph)
                let drift: Double = (t * 8).truncatingRemainder(dividingBy: w * 0.3)
                let x: Double = (across * w + drift).truncatingRemainder(dividingBy: w)
                let fall: Double = (t * 0.02 + ph * 0.13).truncatingRemainder(dividingBy: 1)
                petals.addEllipse(in: CGRect(x: x, y: fall * h * 0.9, width: 4, height: 2.6))
            }
            ctx.fill(petals, with: .color(rgb(1, 0.82, 0.88, 0.8)))
        case .maple:
            // a Japanese garden: shrubs in the mist, moss, a stone lantern; snow in winter
            let snow = season >= 2.9
            sky(&ctx, w, h, [(0, rgb(0.30, 0.36, 0.40)), (0.6, rgb(0.62, 0.66, 0.64)), (1, rgb(0.50, 0.54, 0.48))])
            var shrubs = Path(), stems = Path()
            for _ in 0..<9 {
                let x = r.next() * w, s = w * r.r(0.10, 0.22), y = h * r.r(0.62, 0.74)
                shrubs.addEllipse(in: CGRect(x: x - s, y: y - s * 0.8, width: s * 2, height: s * 1.6))
                stems.addRect(CGRect(x: x - w * 0.006, y: y, width: w * 0.012, height: h * 0.86 - y))
            }
            for _ in 0..<18 {
                let x = r.next() * w, s = w * r.r(0.05, 0.10), y = h * r.r(0.80, 0.85)
                shrubs.addEllipse(in: CGRect(x: x - s, y: y - s * 0.6, width: s * 2, height: s * 1.1))
            }
            var g = ctx
            g.addFilter(.blur(radius: 2))
            g.fill(stems, with: .color(rgb(0.24, 0.23, 0.21)))
            g.fill(shrubs, with: .color(snow ? rgb(0.70, 0.74, 0.74) : rgb(0.25, 0.35, 0.27)))
            ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)), with: .color(rgb(0.78, 0.81, 0.78, 0.43)))
            let gy = species.groundY - 0.06
            ctx.fill(Path(CGRect(x: 0, y: gy * h, width: w, height: h * (1 - gy))), with: .color(snow ? rgb(0.93, 0.94, 0.95) : rgb(0.25, 0.36, 0.19)))
            // the stone lantern stands in front, to one side, where the maple's leaves don't hide it
            let lx = w * 0.15, ly = h * (gy + 0.075), s = w * 0.045
            let stone = rgb(0.51, 0.50, 0.47)
            ctx.fill(Path(CGRect(x: lx - s * 0.25, y: ly - s * 1.6, width: s * 0.5, height: s * 1.6)), with: .color(stone))
            ctx.fill(Path(CGRect(x: lx - s * 0.6, y: ly - s * 2.4, width: s * 1.2, height: s * 0.8)), with: .color(stone))
            let flicker = 0.85 + 0.15 * sin(t * 3.1)
            ctx.fill(Path(CGRect(x: lx - s * 0.3, y: ly - s * 2.25, width: s * 0.6, height: s * 0.5)), with: .color(rgb(1, 0.78, 0.47, flicker)))
            var roof = Path()
            roof.addLines([CGPoint(x: lx - s * 1.1, y: ly - s * 2.4), CGPoint(x: lx + s * 1.1, y: ly - s * 2.4), CGPoint(x: lx, y: ly - s * 3.2)])
            roof.closeSubpath()
            ctx.fill(roof, with: .color(stone))
            for _ in 0..<12 {
                let x = r.next() * w, y = h * r.r(gy + 0.02, 0.99), sz = w * r.r(0.02, 0.045)
                ctx.fill(Path(ellipseIn: CGRect(x: x - sz, y: y - sz * 0.45, width: sz * 2, height: sz * 0.8)), with: .color(snow ? rgb(0.88, 0.89, 0.92) : rgb(0.59, 0.58, 0.55)))
            }
        case .fig:
            // a harbour park in Sydney at golden hour
            sky(&ctx, w, h, [(0, rgb(0.30, 0.48, 0.74)), (0.55, rgb(0.78, 0.78, 0.76)), (0.78, rgb(1.0, 0.80, 0.52)), (1, rgb(1.0, 0.80, 0.52))])
            ctx.fill(Path(CGRect(x: 0, y: h * 0.775, width: w, height: h * 0.03)), with: .color(rgb(0.47, 0.59, 0.67)))
            var glints = Path()
            for k in 0..<12 {
                let x = r.next() * w + sin(t * 0.5 + Double(k)) * 5, y = h * r.r(0.778, 0.80)
                glints.move(to: CGPoint(x: x, y: y)); glints.addLine(to: CGPoint(x: x + w * 0.04, y: y))
            }
            ctx.stroke(glints, with: .color(rgb(1, 0.92, 0.75, 0.5)), lineWidth: 1)
            hills(&ctx, w, h, base: 0.775, amp: 0.008, color: rgb(0.34, 0.41, 0.38), seed: 41, freq: 9)
            let gy = 0.80
            ctx.fill(Path(CGRect(x: 0, y: gy * h, width: w, height: h * (1 - gy))),
                     with: .linearGradient(Gradient(colors: [rgb(0.33, 0.47, 0.20), rgb(0.21, 0.31, 0.13)]),
                                           startPoint: CGPoint(x: 0, y: gy * h), endPoint: CGPoint(x: 0, y: h)))
        }
    }
}

/// The tree on its own, growing as it appears, for the start screen's tree panel.
struct TreePreview: View {
    let style: TreeStyle
    let species: TreeSpecies
    let grownAt: Date
    @State private var tree = FractalTree(TreeStyle())

    var body: some View {
        TimelineView(.animation) { tl in
            Canvas { ctx, size in
                tree.update(style, species: species)
                let t = tl.date.timeIntervalSinceReferenceDate
                let since = tl.date.timeIntervalSince(grownAt)
                let full = tree.fullGrow
                // grows over about four seconds, quick at first and easing in
                let g = full * (1 - pow(1 - min(1, since / 4.0), 2))
                let w = Double(size.width), h = Double(size.height)
                TreeSetting.draw(&ctx, size: size, t: t, species: species)
                tree.draw(&ctx, origin: CGPoint(x: w / 2, y: h * species.groundY), bounds: size,
                          look: TreeLook(grow: g, wind: style.wind), t: t)
            }
        }
    }
}

/// The start screen's tree panel: shape your tree, watch it grow, and regrow it anew.
struct TreeShaper: View {
    let species: TreeSpecies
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
            Text("\(species.name) · \(species.home)").font(.footnote).foregroundStyle(Palette.mist)
            TreePreview(style: style, species: species, grownAt: grownAt)
                .frame(height: 320)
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
