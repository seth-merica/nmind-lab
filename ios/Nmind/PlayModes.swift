import SwiftUI

fileprivate func cl(_ x: Double, _ a: Double = 0, _ b: Double = 1) -> Double { min(b, max(a, x)) }
fileprivate func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
fileprivate func smooth(_ t: Double) -> Double { let x = cl(t); return x * x * (3 - 2 * x) }

/// The ways to play. All of them read the same focus and calm from your eyes and face, keep the
/// same sound and book feed, and put the thing you look at on the centre target, so steering
/// with your eyes and the focus lock work the same everywhere.
enum PlayMode: String, CaseIterable, Identifiable {
    case tunnel, balloon, heart
    var id: String { rawValue }

    var title: String {
        switch self {
        case .tunnel: return "Tunnel"
        case .balloon: return "Balloon"
        case .heart: return "Heart"
        }
    }

    var icon: String {
        switch self {
        case .tunnel: return "circle.circle"
        case .balloon: return "balloon.fill"
        case .heart: return "heart.fill"
        }
    }

    var blurb: String {
        switch self {
        case .tunnel: return "Travel into the void. Mellow calm carries you deeper."
        case .balloon: return "Focus fills the balloon and lifts it off the ground. Once it's up, deep focus flies it, and your eyes steer."
        case .heart: return "Focus grows the heart. Hold it until it fills the ring and bursts, then a new one starts."
        }
    }
}

/// The chosen play mode, saved between launches.
final class PlayStore: ObservableObject {
    static let shared = PlayStore()
    private static let key = "nmind.play.mode.v1"

    @Published var mode: PlayMode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: PlayStore.key) }
    }

    private init() {
        mode = PlayMode(rawValue: UserDefaults.standard.string(forKey: PlayStore.key) ?? "") ?? .tunnel
    }
}

/// The centre's colour: red when focus is low, through orange, to green at full focus.
enum FocusColor {
    static func rgb(_ F: Double) -> (Double, Double, Double) {
        let t = cl((F - 0.25) / 0.6)
        let red = (0.93, 0.24, 0.24), orange = (0.98, 0.58, 0.16), green = (0.26, 0.88, 0.46)
        if t < 0.5 {
            let k = smooth(t / 0.5)
            return (mix(red.0, orange.0, k), mix(red.1, orange.1, k), mix(red.2, orange.2, k))
        }
        let k = smooth((t - 0.5) / 0.5)
        return (mix(orange.0, green.0, k), mix(orange.1, green.1, k), mix(orange.2, green.2, k))
    }

    static func color(_ F: Double, opacity: Double = 1) -> Color {
        let c = rgb(F)
        return Color(red: c.0, green: c.1, blue: c.2).opacity(opacity)
    }

    /// The centre target's ring and focus arc, in the focus colour.
    static func ring(_ ctx: inout GraphicsContext, at c: CGPoint, radius r: CGFloat, F: Double, fill: Double, glow: Bool = true) {
        let col = FocusColor.color(F)
        if glow {
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                     with: .radialGradient(Gradient(colors: [col.opacity(0.0), col.opacity(0.10)]),
                                           center: c, startRadius: r * 0.3, endRadius: r))
        }
        let ring = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        ctx.stroke(ring, with: .color(col.opacity(0.28)), lineWidth: 2)
        var arc = Path()
        let steps = 64
        let sweep = max(0.003, cl(fill)) * 2 * Double.pi
        for i in 0...steps {
            let a = -Double.pi / 2 + sweep * Double(i) / Double(steps)
            let p = CGPoint(x: c.x + r * CGFloat(cos(a)), y: c.y + r * CGFloat(sin(a)))
            if i == 0 { arc.move(to: p) } else { arc.addLine(to: p) }
        }
        ctx.stroke(arc, with: .color(col.opacity(0.9)), style: StrokeStyle(lineWidth: 4, lineCap: .round))
    }
}

/// The Balloon and Heart scenes: their state, frame by frame, and their drawing.
final class PlayScene {
    private var last = 0.0
    private var wasRunning = false
    private var t = 0.0
    // the centre target, eased at the frame rate like the tunnel's far end
    private var cx = 0.5, cy = Engine.homeY

    // balloon
    private var lift = 0.0, liftShown = 0.0
    private var aloft = false
    private var sag = 0.0
    private var speed = 0.0
    private var dist = 0.0, scroll = 0.0
    private var alt = 0.0
    private var nextKm = 1.0
    private var lean = 0.0
    private var lastX = 0.5
    private var flights = 0
    private var liftedAt = -100.0

    // heart
    private var grow = 0.0, growShown = 0.0
    private var restUntil = 0.0
    private var burstAt = -100.0
    private var bursts = 0
    private var beat = 0.0
    private struct Spark { var x, y, vx, vy: Double; let born, life, size: Double; let kind: Int; let spin: Double }
    private var sparks: [Spark] = []
    private var burstC = CGPoint.zero
    private var burstR: CGFloat = 0

    private func reset() {
        lift = 0; liftShown = 0; aloft = false; sag = 0; speed = 0; dist = 0; scroll = 0; alt = 0; nextKm = 1
        lean = 0; flights = 0; liftedAt = -100
        grow = 0; growShown = 0; restUntil = 0; burstAt = -100; bursts = 0; sparks = []
        cx = 0.5; cy = Engine.homeY; lastX = 0.5
    }

    /// Steps the scene. Called once a frame before drawing.
    private func step(engine: Engine, mode: PlayMode, field: VoidField) -> Double {
        let now = Date().timeIntervalSinceReferenceDate
        let dt = last == 0 ? 1.0 / 60 : min(0.1, max(0.001, now - last))
        last = now
        let running = engine.running && !engine.calibrating
        if running && !wasRunning { reset() }
        wasRunning = running
        t += dt
        let live = engine.live
        let kT = 1 - exp(-dt / (live.steering ? 0.02 : 0.08))
        cx += (live.tx - cx) * kT
        cy += (live.ty - cy) * kT
        let reading = live.mode == .reading
        let F = live.F

        switch mode {
        case .balloon:
            if !aloft {
                // focus fills the balloon; it rests back down slowly when focus drops
                if reading && F > 0.5 { lift += dt * 0.16 * (F - 0.5) / 0.4 }
                else { lift -= dt * (reading ? 0.05 : 0.03) }
                lift = cl(lift)
                if lift >= 1 {
                    aloft = true; sag = 0; flights += 1; liftedAt = t
                    Soundscape.shared.cleared()
                    field.bloom()
                }
                speed += (0 - speed) * min(1, dt / 1.5)
                alt += (0 - alt) * min(1, dt / 4)
            } else {
                // deep focus flies it; a dive adds a burst of speed
                let want = reading ? cl((F - 0.55) / 0.35) + 0.5 * live.surge : 0
                speed += (want - speed) * min(1, dt / 1.5)
                dist += speed * dt * 25
                // the further you fly, the higher you climb
                let altWant = 0.3 + 0.7 * cl(dist / 3000) * cl(speed * 2 + 0.3)
                alt += (altWant - alt) * min(1, dt / 6)
                // a long lapse lets it drift back down to land, gently
                if !reading || F < 0.4 { sag += dt * 0.05 } else { sag = max(0, sag - dt * 0.12) }
                if sag >= 1 { aloft = false; lift = 0.55; sag = 0 }
                if dist / 1000 >= nextKm {
                    nextKm += 1
                    Soundscape.shared.cleared()
                }
            }
            liftShown += (lift - liftShown) * min(1, dt / 0.6)
            scroll += speed * dt
            // lean into the way your eyes move it
            let vx = (cx - lastX) / dt
            lean += (cl(vx * 0.6, -0.25, 0.25) - lean) * min(1, dt / 0.4)
            lastX = cx

        case .heart:
            if t >= restUntil {
                if reading && F > 0.45 { grow += dt * 0.1 * (F - 0.45) / 0.45 }
                else if !reading { grow -= dt * 0.02 }
                else if F < 0.42 { grow -= dt * 0.035 }
                grow = cl(grow)
                if grow >= 1 && growShown > 0.97 {
                    bursts += 1
                    burstAt = t
                    restUntil = t + 3.5
                    grow = 0
                    Soundscape.shared.cleared()
                    field.bloom()
                    spawnBurst()
                    growShown = 0
                }
            }
            growShown += (grow - growShown) * min(1, dt / 0.5)
            let hr = live.hrConf > 0.15 && live.hr > 35 && live.hr < 180 ? live.hr : 60
            beat += dt * hr / 60
            beat -= floor(beat)
            for i in sparks.indices {
                sparks[i].x += sparks[i].vx * dt
                sparks[i].y += sparks[i].vy * dt
                let drag = pow(0.2, dt)
                sparks[i].vx *= drag
                sparks[i].vy = sparks[i].vy * drag + 0.12 * dt
            }
            sparks.removeAll { t - $0.born > $0.life }

        case .tunnel:
            break
        }
        return dt
    }

    // MARK: drawing

    /// What sits behind the book's words: the balloon's sky, clouds and ground.
    func drawBack(_ ctx: inout GraphicsContext, size: CGSize, engine: Engine, mode: PlayMode, field: VoidField) {
        _ = step(engine: engine, mode: mode, field: field)
        guard engine.running && !engine.calibrating else { return }
        if mode == .balloon { balloonWorld(&ctx, size: size) }
        if mode == .heart { heartGlow(&ctx, size: size, F: engine.live.F) }
    }

    /// What sits in front: the balloon or the heart, its focus ring, and a short caption.
    func drawFront(_ ctx: inout GraphicsContext, size: CGSize, engine: Engine, mode: PlayMode) {
        guard engine.running && !engine.calibrating else { return }
        let live = engine.live
        switch mode {
        case .balloon: balloon(&ctx, size: size, live: live)
        case .heart: heart(&ctx, size: size, live: live)
        case .tunnel: break
        }
    }

    private func caption(_ ctx: inout GraphicsContext, size: CGSize, _ s: String) {
        var g = ctx
        g.opacity = 0.8
        g.draw(Text(s).font(.footnote.weight(.medium)).foregroundColor(Palette.foam),
               at: CGPoint(x: size.width / 2, y: size.height * 0.2))
    }

    // MARK: balloon

    private func balloonWorld(_ ctx: inout GraphicsContext, size: CGSize) {
        let w = size.width, h = size.height
        let full = Path(CGRect(origin: .zero, size: size))
        let hi = smooth(alt)
        // dusk sky over the void; it deepens toward night as you climb
        let top = Color(red: mix(0.10, 0.03, hi), green: mix(0.10, 0.03, hi), blue: mix(0.30, 0.14, hi))
        let mid = Color(red: mix(0.30, 0.08, hi), green: mix(0.24, 0.08, hi), blue: mix(0.52, 0.26, hi))
        let low = Color(red: mix(0.96, 0.30, hi), green: mix(0.62, 0.22, hi), blue: mix(0.44, 0.42, hi))
        var sky = ctx
        sky.opacity = 0.9
        sky.fill(full, with: .linearGradient(Gradient(stops: [.init(color: top, location: 0),
                                                               .init(color: mid, location: 0.55),
                                                               .init(color: low, location: 1)]),
                                             startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))

        // stars come out up high, with a slow shimmer
        let starA = cl((alt - 0.45) / 0.4)
        if starA > 0.01 {
            for i in 0..<70 {
                let sx = frac(Double(i) * 0.6180339 + 0.11) * Double(w)
                let sy = frac(Double(i) * 0.4142135 + 0.37) * Double(h) * 0.75
                let tw = 0.65 + 0.35 * sin(t * 0.7 + Double(i) * 1.7)
                let r = CGFloat(0.6 + 1.2 * frac(Double(i) * 0.7548))
                ctx.fill(Path(ellipseIn: CGRect(x: sx - Double(r), y: sy - Double(r), width: Double(r * 2), height: Double(r * 2))),
                         with: .color(Palette.foam.opacity(0.75 * starA * tw)))
            }
        }

        // clouds in three layers; nearer layers pass faster and drop away faster as you climb
        for layer in 0..<3 {
            let depth = [0.35, 0.65, 1.0][layer]
            let count = [6, 5, 4][layer]
            for i in 0..<count {
                let seed = Double(layer * 10 + i)
                let span = Double(w) * 1.6
                let x0 = frac(seed * 0.381966 + 0.2) * span
                let x = (x0 - scroll * 140 * depth).truncatingRemainder(dividingBy: span)
                let px = (x < 0 ? x + span : x) - Double(w) * 0.3
                let baseY = frac(seed * 0.5698 + 0.13) * 1.4 - 0.3
                var y = baseY + alt * 1.1 * depth + liftShown * 0.25 * depth
                y = y.truncatingRemainder(dividingBy: 1.6)
                if y < 0 { y += 1.6 }
                let py = (y - 0.3) * Double(h)
                let sc = CGFloat(0.55 + 0.6 * depth) * CGFloat(0.8 + 0.4 * frac(seed * 0.91))
                cloud(&ctx, at: CGPoint(x: px, y: py), scale: sc * min(w, h) / 400, alpha: 0.18 + 0.32 * depth)
            }
        }

        // the ground: rolling hills under the basket that fall away as it lifts and climbs
        let R = Double(min(w, h)) * 0.11
        let cyPx = cy * Double(h)
        let groundY = cyPx + 1.95 * R + liftShown * Double(h) * 0.32 + max(0, alt - 0.05) * Double(h) * 1.6
        if groundY < Double(h) + 40 {
            for (k, shade) in [(0.0, 0.0), (1.0, 1.0)] {
                var hill = Path()
                let gy = groundY + k * 34
                let off = scroll * (90 + 70 * k)
                hill.move(to: CGPoint(x: 0, y: h + 10))
                var x = 0.0
                while x <= Double(w) + 8 {
                    let u = (x + off) / Double(w)
                    let y = gy - 22 * sin(u * 5.1 + k * 2) - 14 * sin(u * 11.3 + 1 + k) - (k == 0 ? 18 : 0)
                    hill.addLine(to: CGPoint(x: x, y: y))
                    x += 8
                }
                hill.addLine(to: CGPoint(x: w, y: h + 10))
                hill.closeSubpath()
                let c1 = Color(red: mix(0.12, 0.07, shade), green: mix(0.20, 0.13, shade), blue: mix(0.30, 0.20, shade))
                let c2 = Color(red: 0.03, green: 0.05, blue: 0.10)
                ctx.fill(hill, with: .linearGradient(Gradient(colors: [c1, c2]),
                                                     startPoint: CGPoint(x: 0, y: gy - 40), endPoint: CGPoint(x: 0, y: Double(h))))
            }
            // the balloon's shadow on the grass, fading as it rises
            let sh = cl(1 - liftShown * 1.4 - alt * 3)
            if sh > 0.01 {
                let sw = R * (1.3 - 0.4 * liftShown)
                ctx.fill(Path(ellipseIn: CGRect(x: cx * Double(w) - sw / 2, y: groundY + 10, width: sw, height: sw * 0.18)),
                         with: .color(Color.black.opacity(0.35 * sh)))
            }
        }
    }

    private func cloud(_ ctx: inout GraphicsContext, at p: CGPoint, scale s: CGFloat, alpha: Double) {
        let puffs: [(CGFloat, CGFloat, CGFloat)] = [(-60, 6, 34), (-26, -14, 44), (14, -22, 52), (54, -4, 40), (86, 10, 28), (10, 12, 46)]
        for (dx, dy, r) in puffs {
            let c = CGPoint(x: p.x + dx * s, y: p.y + dy * s)
            let rr = r * s
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)),
                     with: .radialGradient(Gradient(colors: [Color.white.opacity(alpha), Color.white.opacity(alpha * 0.55), Color.white.opacity(0)]),
                                           center: CGPoint(x: c.x - rr * 0.2, y: c.y - rr * 0.3), startRadius: 0, endRadius: rr))
        }
    }

    private func balloon(_ ctx: inout GraphicsContext, size: CGSize, live: Live) {
        let w = Double(size.width), h = Double(size.height)
        let R = min(w, h) * 0.11
        // the envelope's centre sits on the centre target, so your eyes stay locked on it
        let bob = (aloft || liftShown > 0.05 ? 1.0 : 0.0) * sin(t * 0.9) * R * 0.04
        let c = CGPoint(x: cx * w, y: cy * h + bob)
        let tilt = lean + (aloft ? 0.05 * speed : 0)

        // the focus ring rides around the envelope, in the focus colour
        FocusColor.ring(&ctx, at: c, radius: CGFloat(R * 1.55), F: live.F, fill: live.F)

        var g = ctx
        g.translateBy(x: c.x, y: c.y)
        g.rotate(by: .radians(tilt))
        let o = CGPoint.zero

        // burner glow under the envelope, steady and soft, stronger while lifting or flying
        let burn = cl(aloft ? 0.4 + 0.6 * speed : (live.mode == .reading && live.F > 0.5 ? 0.3 + 0.7 * liftShown : 0.1))
        g.fill(Path(ellipseIn: CGRect(x: -R * 0.35, y: R * 0.9, width: R * 0.7, height: R * 0.5)),
               with: .radialGradient(Gradient(colors: [Palette.amber.opacity(0.75 * burn), Palette.alert.opacity(0.25 * burn), .clear]),
                                     center: CGPoint(x: 0, y: R * 1.2), startRadius: 0, endRadius: R * 0.4))

        // ropes and basket
        var ropes = Path()
        for sx in [-1.0, -0.35, 0.35, 1.0] {
            ropes.move(to: CGPoint(x: sx * R * 0.24, y: R * 1.12))
            ropes.addLine(to: CGPoint(x: sx * R * 0.17, y: R * 1.55))
        }
        g.stroke(ropes, with: .color(Palette.foam.opacity(0.45)), lineWidth: 1)
        let basket = Path(roundedRect: CGRect(x: -R * 0.19, y: R * 1.55, width: R * 0.38, height: R * 0.3), cornerRadius: R * 0.05)
        g.fill(basket, with: .linearGradient(Gradient(colors: [Color(red: 0.62, green: 0.43, blue: 0.24), Color(red: 0.33, green: 0.21, blue: 0.11)]),
                                             startPoint: CGPoint(x: -R * 0.19, y: R * 1.55), endPoint: CGPoint(x: R * 0.19, y: R * 1.85)))
        var weave = Path()
        for k in 1...3 {
            let y = R * (1.55 + 0.075 * Double(k))
            weave.move(to: CGPoint(x: -R * 0.19, y: y)); weave.addLine(to: CGPoint(x: R * 0.19, y: y))
        }
        g.stroke(weave, with: .color(Color.black.opacity(0.25)), lineWidth: 0.8)

        // envelope
        let env = envelope(R)
        g.fill(env, with: .radialGradient(Gradient(colors: [Color(red: 0.80, green: 1.0, blue: 0.95), Palette.teal, Color(red: 0.10, green: 0.42, blue: 0.48)]),
                                          center: CGPoint(x: -R * 0.35, y: -R * 0.45), startRadius: 0, endRadius: R * 2))
        var stripes = g
        stripes.clip(to: env)
        // gores: lunes between nested ellipses, alternate ones in warm colour
        let widths: [Double] = [0.0, 0.55, 1.1, 1.6, 2.05, 2.5]
        for i in stride(from: 0, to: widths.count - 1, by: 2) {
            var lune = Path()
            let a = widths[i] * R, b = widths[i + 1] * R
            lune.addEllipse(in: CGRect(x: -b / 2, y: -R * 1.05, width: b, height: R * 2.4))
            if a > 0 { lune.addEllipse(in: CGRect(x: -a / 2, y: -R * 1.05, width: a, height: R * 2.4)) }
            stripes.fill(lune, with: .color(Palette.amber.opacity(0.85)), style: FillStyle(eoFill: true))
        }
        // a band at the waist
        stripes.fill(Path(CGRect(x: -R * 1.2, y: R * 0.12, width: R * 2.4, height: R * 0.12)), with: .color(Palette.current.opacity(0.8)))
        // shading: lit from the upper left, darker round the far side, so it reads as round
        stripes.fill(env, with: .radialGradient(Gradient(colors: [Color.white.opacity(0.28), Color.clear, Color.black.opacity(0.5)]),
                                                center: CGPoint(x: -R * 0.4, y: -R * 0.5), startRadius: 0, endRadius: R * 1.9))
        g.stroke(env, with: .color(Color.black.opacity(0.25)), lineWidth: 1)

        // caption
        if !aloft {
            caption(&ctx, size: size, liftShown < 0.02 ? "Focus to fill the balloon" : "Lifting · \(Int(liftShown * 100))%")
        } else {
            let km = dist / 1000
            let up = Int(150 + alt * 1800)
            let s = String(format: "%.1f km flown · %d m up", km, up)
            caption(&ctx, size: size, t - liftedAt < 3 ? "You're up. Deep focus flies it." : (speed < 0.08 ? "Hovering · " + s : s))
        }
    }

    private func envelope(_ R: Double) -> Path {
        let k = 0.5523
        var p = Path()
        p.move(to: CGPoint(x: -R * 0.24, y: R * 1.12))
        p.addCurve(to: CGPoint(x: -R, y: 0), control1: CGPoint(x: -R * 0.6, y: R * 0.85), control2: CGPoint(x: -R, y: R * 0.5))
        p.addCurve(to: CGPoint(x: 0, y: -R), control1: CGPoint(x: -R, y: -R * k), control2: CGPoint(x: -R * k, y: -R))
        p.addCurve(to: CGPoint(x: R, y: 0), control1: CGPoint(x: R * k, y: -R), control2: CGPoint(x: R, y: -R * k))
        p.addCurve(to: CGPoint(x: R * 0.24, y: R * 1.12), control1: CGPoint(x: R, y: R * 0.5), control2: CGPoint(x: R * 0.6, y: R * 0.85))
        p.closeSubpath()
        return p
    }

    // MARK: heart

    private func heartGlow(_ ctx: inout GraphicsContext, size: CGSize, F: Double) {
        let w = Double(size.width), h = Double(size.height)
        let c = CGPoint(x: cx * w, y: cy * h)
        let m = min(w, h)
        let gr = growShown
        ctx.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .radialGradient(Gradient(colors: [Color(red: 0.9, green: 0.15, blue: 0.35).opacity(0.10 + 0.25 * gr), .clear]),
                                       center: c, startRadius: 0, endRadius: m * (0.3 + 0.35 * gr)))
        // the burst's one soft bloom: rises in a fifth of a second, fades over a second
        let bt = t - burstAt
        if bt >= 0 && bt < 1.4 {
            let a = bt < 0.2 ? bt / 0.2 : exp(-(bt - 0.2) / 0.35)
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.85, blue: 0.88).opacity(0.32 * a), Color(red: 1, green: 0.3, blue: 0.45).opacity(0.12 * a), .clear]),
                                           center: burstC, startRadius: 0, endRadius: max(w, h) * 0.8))
        }
    }

    private func heartPath(center c: CGPoint, radius r: Double) -> Path {
        var p = Path()
        let n = 120
        for i in 0...n {
            let a = Double(i) / Double(n) * 2 * Double.pi
            let x = 16 * pow(sin(a), 3)
            let y = 13 * cos(a) - 5 * cos(2 * a) - 2 * cos(3 * a) - cos(4 * a)
            let pt = CGPoint(x: Double(c.x) + x / 16 * r, y: Double(c.y) - (y + 2.5) / 16 * r)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }

    private func heart(_ ctx: inout GraphicsContext, size: CGSize, live: Live) {
        let w = Double(size.width), h = Double(size.height)
        let m = min(w, h)
        let c = CGPoint(x: cx * w, y: cy * h)
        let ringR = m * 0.27
        let resting = t < restUntil
        // the goal ring, in the focus colour; its arc shows how close the heart is to bursting
        FocusColor.ring(&ctx, at: c, radius: CGFloat(ringR), F: live.F, fill: resting ? 0 : growShown, glow: false)

        drawSparks(&ctx)

        // after a burst, the next heart starts small
        let since = t - restUntil
        let appear = resting ? 0 : smooth(since / 0.8)
        if appear > 0.001 {
            let gr = growShown
            let pulse = beat < 0.1 ? beat / 0.1 : exp(-(beat - 0.1) * 6)
            // close to full it strains a little before it goes
            let strain = gr > 0.85 ? (gr - 0.85) / 0.15 : 0
            let shake = strain * 0.012 * sin(t * 40)
            let r = m * (0.06 + 0.18 * gr) * (1 + 0.04 * pulse + shake) * appear
            let path = heartPath(center: c, radius: r)
            ctx.fill(path, with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.72, blue: 0.78),
                                                                  Color(red: 0.92, green: 0.14, blue: 0.32),
                                                                  Color(red: 0.42, green: 0.02, blue: 0.14)]),
                                                 center: CGPoint(x: Double(c.x) - r * 0.4, y: Double(c.y) - r * 0.55),
                                                 startRadius: 0, endRadius: r * 1.7))
            // soft highlight on the upper left lobe
            var hl = ctx
            hl.addFilter(.blur(radius: r * 0.12))
            hl.fill(Path(ellipseIn: CGRect(x: Double(c.x) - r * 0.62, y: Double(c.y) - r * 0.62, width: r * 0.42, height: r * 0.26)),
                    with: .color(Color.white.opacity(0.35 + 0.2 * strain)))
            ctx.stroke(path, with: .color(Color(red: 1, green: 0.55, blue: 0.65).opacity(0.25 + 0.4 * strain)), lineWidth: 1.5)
            burstC = c
            burstR = CGFloat(r)
        }

        if t - burstAt < 3 {
            caption(&ctx, size: size, bursts == 1 ? "Burst! 1 heart" : "Burst! \(bursts) hearts")
        } else if growShown < 0.02 {
            caption(&ctx, size: size, "Focus to grow the heart")
        } else {
            caption(&ctx, size: size, bursts == 0 ? "Growing · \(Int(growShown * 100))%" : "Growing · \(Int(growShown * 100))% · \(bursts) burst")
        }
    }

    private func spawnBurst() {
        let r = Double(burstR)
        var out: [Spark] = []
        for i in 0..<110 {
            let a = Double.random(in: 0..<(2 * .pi))
            let sp = Double.random(in: 0.35...1.0)
            let kind = i < 16 ? 2 : (i % 3 == 0 ? 1 : 0)
            out.append(Spark(x: cos(a) * r * 0.5 / 1000, y: sin(a) * r * 0.5 / 1000,
                             vx: cos(a) * sp * 0.6, vy: sin(a) * sp * 0.6 - 0.05,
                             born: t, life: Double.random(in: 1.6...2.8), size: Double.random(in: 2.5...8), kind: kind,
                             spin: Double.random(in: -3...3)))
        }
        sparks = out
    }

    /// Sparks are kept in units of a thousand points from the burst's centre, so they scale with the screen.
    private func drawSparks(_ ctx: inout GraphicsContext) {
        guard !sparks.isEmpty else { return }
        // the shock ring
        let bt = t - burstAt
        if bt >= 0 && bt < 1.2 {
            let rr = Double(burstR) + bt * 520
            ctx.stroke(Path(ellipseIn: CGRect(x: Double(burstC.x) - rr, y: Double(burstC.y) - rr, width: rr * 2, height: rr * 2)),
                       with: .color(Color(red: 1, green: 0.7, blue: 0.78).opacity(0.5 * (1 - bt / 1.2))), lineWidth: 3)
        }
        for s in sparks {
            let age = (t - s.born) / s.life
            let a = cl(1 - age)
            let p = CGPoint(x: Double(burstC.x) + s.x * 1000, y: Double(burstC.y) + s.y * 1000)
            switch s.kind {
            case 2:
                // little hearts tumbling out
                var g = ctx
                g.translateBy(x: p.x, y: p.y)
                g.rotate(by: .radians(s.spin * (t - s.born)))
                g.opacity = a
                g.fill(heartPath(center: .zero, radius: s.size * 1.8), with: .color(Color(red: 0.98, green: 0.3, blue: 0.45)))
            case 1:
                ctx.fill(Path(ellipseIn: CGRect(x: Double(p.x) - s.size / 2, y: Double(p.y) - s.size / 2, width: s.size, height: s.size)),
                         with: .color(Palette.amber.opacity(0.9 * a)))
            default:
                ctx.fill(Path(ellipseIn: CGRect(x: Double(p.x) - s.size / 2, y: Double(p.y) - s.size / 2, width: s.size, height: s.size)),
                         with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.8, blue: 0.85).opacity(a), Color(red: 0.95, green: 0.2, blue: 0.4).opacity(0)]),
                                               center: p, startRadius: 0, endRadius: s.size))
            }
        }
    }
}

fileprivate func frac(_ x: Double) -> Double { x - floor(x) }
