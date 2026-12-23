import SwiftUI

fileprivate func cl(_ x: Double, _ a: Double = 0, _ b: Double = 1) -> Double { min(b, max(a, x)) }
fileprivate func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
fileprivate func smooth(_ t: Double) -> Double { let x = cl(t); return x * x * (3 - 2 * x) }
fileprivate func frac(_ x: Double) -> Double { x - floor(x) }

/// The three ways to play. All of them read the same focus and calm from your eyes and face and
/// keep the same sound, and the thing you look at always sits on the centre target, so the focus
/// lock and steering with your eyes work the same everywhere.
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
}

/// The centre's colour, which matches the level's zones: red below about 0.45 focus, orange around
/// 0.6, and green from 0.72, where the ring fills at full rate.
enum FocusColor {
    static let red = (0.93, 0.24, 0.24), orange = (0.98, 0.58, 0.16), green = (0.26, 0.88, 0.46)

    static func rgb(_ F: Double) -> (Double, Double, Double) {
        if F <= 0.6 {
            let k = smooth((F - 0.45) / 0.15)
            return (mix(red.0, orange.0, k), mix(red.1, orange.1, k), mix(red.2, orange.2, k))
        }
        let k = smooth((F - 0.6) / 0.12)
        return (mix(orange.0, green.0, k), mix(orange.1, green.1, k), mix(orange.2, green.2, k))
    }

    static func color(_ F: Double, opacity: Double = 1) -> Color {
        let c = rgb(F)
        return Color(red: c.0, green: c.1, blue: c.2).opacity(opacity)
    }

    /// The centre's ring in the focus colour, with an arc for `fill` (0 to 1). At 1 the arc closes
    /// into a whole circle.
    static func ring(_ ctx: inout GraphicsContext, at c: CGPoint, radius r: Double, F: Double, fill: Double,
                     glow: Double = 0.1, width: Double = 4, showArc: Bool = true) {
        let col = color(F)
        let box = CGRect(x: Double(c.x) - r, y: Double(c.y) - r, width: r * 2, height: r * 2)
        if glow > 0 {
            ctx.fill(Path(ellipseIn: box.insetBy(dx: -r * 0.25, dy: -r * 0.25)),
                     with: .radialGradient(Gradient(colors: [col.opacity(0), col.opacity(glow), col.opacity(0)]),
                                           center: c, startRadius: r * 0.35, endRadius: r * 1.25))
        }
        ctx.stroke(Path(ellipseIn: box), with: .color(col.opacity(0.3)), lineWidth: 2)
        guard showArc else { return }
        let f = cl(fill)
        if f >= 0.999 {
            ctx.stroke(Path(ellipseIn: box), with: .color(col.opacity(0.95)), lineWidth: width)
            return
        }
        var arc = Path()
        let steps = 72
        let sweep = max(0.004, f) * 2 * Double.pi
        for i in 0...steps {
            let a = -Double.pi / 2 + sweep * Double(i) / Double(steps)
            let p = CGPoint(x: Double(c.x) + r * cos(a), y: Double(c.y) + r * sin(a))
            if i == 0 { arc.move(to: p) } else { arc.addLine(to: p) }
        }
        ctx.stroke(arc, with: .color(col.opacity(0.92)), style: StrokeStyle(lineWidth: width, lineCap: .round))
    }

    /// Free play's meter: focus shown so that full focus reads as a closed ring. Focus eases toward
    /// its target and never quite reaches 1, so 0.9 and above counts as full.
    static func display(_ F: Double) -> Double {
        let v = cl((F - 0.2) / 0.7)
        return v > 0.97 ? 1 : v
    }
}

/// Everything drawn over the void during a session: the centre ring and its level meter, the
/// balloon's sky and flight, the heart, lanterns, gates and lights, and the short caption.
final class PlayScene {
    private var last = 0.0
    private var wasRunning = false
    private(set) var t = 0.0
    // the centre target, eased at the frame rate like the tunnel's far end
    private var cx = 0.5, cy = Engine.homeY
    private var fillShown = 0.0
    private var lastReturns = 0
    private var wonSeen = false, wonT = -100.0
    private var depthShown = 0.0

    // balloon
    private var heat = 0.0, lift = 0.0, liftShown = 0.0
    private var aloft = false, liftedAt = -100.0
    private var speed = 0.0, dist = 0.0, scroll = 0.0, alt = 0.0
    private var lean = 0.0, lastX = 0.5, gust = 0.0
    private var aloftTime = 0.0, nextSpawn = 0.0
    private var spawnedLanterns = 0, spawnedGates = 0
    private var gotLanterns = 0, gotGates = 0

    private struct Thing {
        enum Kind { case lantern, gate, orb }
        let kind: Kind
        var x: Double, y: Double
        let born: Double
        let seed: Double
        var state = 0            // 0 waiting, 1 gathered, 2 missed
        var doneAt = 0.0
    }
    private var things: [Thing] = []

    // tunnel lights
    private var spawnedOrbs = 0
    private var readingTime = 0.0

    // heart
    private var charge = 0.0, size = 0.0, sizeShown = 0.0
    private var restUntil = 0.0, burstAt = -100.0
    private var beat = 0.0
    private var heartC = CGPoint.zero
    private var burstC = CGPoint.zero
    private var burstR = 0.0

    private struct Spark { var x, y, vx, vy: Double; let born, life, size: Double; let kind: Int; let spin: Double }
    private var sparks: [Spark] = []

    private func reset(_ engine: Engine, run: LevelRun?) {
        fillShown = 0; lastReturns = 0; wonSeen = false; wonT = -100; depthShown = 0
        heat = 0; lift = 0; liftShown = 0; aloft = false; liftedAt = -100
        speed = 0; dist = 0; scroll = 0; alt = 0; lean = 0; lastX = 0.5; gust = 0
        aloftTime = 0; nextSpawn = 0; spawnedLanterns = 0; spawnedGates = 0; gotLanterns = 0; gotGates = 0
        spawnedOrbs = 0; readingTime = 0
        things = []
        charge = 0; size = 0; sizeShown = 0; restUntil = 0; burstAt = -100; sparks = []
        cx = 0.5; cy = Engine.homeY
        var g = Engine.Guide()
        if let lv = run?.level {
            g.wander = lv.wander
            switch lv.mode {
            case .balloon: g.holdHome = true
            case .tunnel: g.eyesLead = lv.orbs > 0
            case .heart: g.wander = 0.6 * lv.wander
            }
        }
        engine.setGuide(g)
    }

    /// One step of the scene, once a frame.
    private func step(engine: Engine, mode: PlayMode, run: LevelRun?, field: VoidField, size sz: CGSize) {
        let now = Date().timeIntervalSinceReferenceDate
        let dt = last == 0 ? 1.0 / 60 : min(0.1, max(0.001, now - last))
        last = now
        let running = engine.running && !engine.calibrating
        if running && !wasRunning { reset(engine, run: run) }
        wasRunning = running
        t += dt
        guard running else { return }
        let live = engine.live
        // the same smoothed point the kaleidoscope is centred on, so the ring and the light move as one
        cx = field.center.x
        cy = field.center.y
        let reading = live.mode == .reading
        let F = live.F
        if reading { readingTime += dt }

        // the ring's fill glides to the level's progress; at a win it closes all the way
        let want = run.map { $0.won ? 1 : $0.progress } ?? FocusColor.display(F)
        fillShown += (want - fillShown) * min(1, dt / (run == nil ? 0.25 : 0.6))
        if want >= 1 && fillShown > 0.985 { fillShown = 1 }
        if let r = run, r.won, !wonSeen { wonSeen = true; wonT = t }
        if let r = run, r.returns > lastReturns {
            lastReturns = r.returns
            sparkBurst(at: CGPoint(x: cx * sz.width, y: cy * sz.height), count: 18, speed: 0.25, hearts: false)
            Soundscape.shared.steer()
        }

        // tension stirs the wind on windy levels
        let tense = live.verdict == .tense || live.verdict == .restless
        gust += (((run?.level.wind ?? false) && tense ? 1.0 : 0.0) - gust) * min(1, dt / 1.5)

        switch mode {
        case .balloon: stepBalloon(dt: dt, F: F, reading: reading, surge: live.surge, engine: engine, run: run, field: field, sz: sz)
        case .heart: stepHeart(dt: dt, F: F, reading: reading, hr: live.hrConf > 0.15 && live.hr > 35 && live.hr < 180 ? live.hr : 60,
                               run: run, field: field)
        case .tunnel: stepTunnel(run: run, sz: sz)
        }

        for i in sparks.indices {
            sparks[i].x += sparks[i].vx * dt
            sparks[i].y += sparks[i].vy * dt
            let drag = pow(0.2, dt)
            sparks[i].vx *= drag
            sparks[i].vy = sparks[i].vy * drag + 0.12 * dt
        }
        sparks.removeAll { t - $0.born > $0.life }
        things.removeAll { $0.state != 0 && t - $0.doneAt > 1.5 }
    }

    // MARK: drawing

    /// What sits behind everything: the balloon's sky, clouds and ground, and the heart's glow.
    func drawBack(_ ctx: inout GraphicsContext, size: CGSize, engine: Engine, mode: PlayMode, run: LevelRun?, field: VoidField) {
        step(engine: engine, mode: mode, run: run, field: field, size: size)
        guard engine.running && !engine.calibrating else { return }
        if mode == .balloon { balloonWorld(&ctx, size: size, run: run) }
        if mode == .heart { heartGlow(&ctx, size: size) }
    }

    /// What sits in front: the thing you look at, its ring, and a short caption.
    func drawFront(_ ctx: inout GraphicsContext, size: CGSize, engine: Engine, mode: PlayMode, run: LevelRun?) {
        guard engine.running && !engine.calibrating else { return }
        let live = engine.live
        switch mode {
        case .balloon: balloonFront(&ctx, size: size, live: live, run: run)
        case .heart: heart(&ctx, size: size, live: live, run: run)
        case .tunnel: tunnelFront(&ctx, size: size, live: live, run: run)
        }
        drawSparks(&ctx)
        // the finish: one soft swell of light round the closed ring
        let wt = t - wonT
        if wt >= 0 && wt < 2.5 {
            let a = wt < 0.4 ? wt / 0.4 : exp(-(wt - 0.4) / 0.6)
            let c = CGPoint(x: cx * size.width, y: cy * size.height)
            let m = Double(min(size.width, size.height))
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .radialGradient(Gradient(colors: [FocusColor.color(1, opacity: 0.35 * a), FocusColor.color(1, opacity: 0)]),
                                           center: c, startRadius: 0, endRadius: m * 0.9))
        }
    }

    private func caption(_ ctx: inout GraphicsContext, size: CGSize, _ s: String) {
        guard !s.isEmpty else { return }
        var g = ctx
        g.opacity = 0.85
        g.draw(Text(s).font(.footnote.weight(.medium)).foregroundColor(Palette.foam),
               at: CGPoint(x: size.width / 2, y: size.height * 0.2))
    }

    private func levelCaption(_ run: LevelRun?, fallback: String) -> String {
        guard let r = run else { return fallback }
        if r.won { return "Level complete" }
        if r.level.hidden { return r.level.name }
        return fallback
    }

    // MARK: tunnel

    private func stepTunnel(run: LevelRun?, sz: CGSize) {
        guard let r = run, r.level.orbs > 0, !r.won else { return }
        let n = r.level.orbs
        let every = r.level.fill * 0.7 / Double(n)
        if spawnedOrbs < n && readingTime > 10 + Double(spawnedOrbs) * every {
            spawnedOrbs += 1
            // somewhere you have to look for, away from where the centre is now
            var x = 0.5, y = 0.4
            for _ in 0..<8 {
                x = Double.random(in: 0.18...0.82); y = Double.random(in: 0.2...0.66)
                if hypot(x - cx, (y - cy) * 2) > 0.3 { break }
            }
            things.append(Thing(kind: .orb, x: x, y: y, born: t, seed: Double.random(in: 0...1)))
        }
        let m = Double(min(sz.width, sz.height))
        for i in things.indices where things[i].kind == .orb && things[i].state == 0 {
            let a = (t - things[i].born) / 6
            let rad = m * (0.012 + 0.07 * a * a)
            let d = hypot((things[i].x - cx) * sz.width, (things[i].y - cy) * sz.height)
            if a > 0.45 && d < rad * 1.7 + m * 0.04 {
                things[i].state = 1; things[i].doneAt = t
                r.collected += 1
                Soundscape.shared.steer()
                sparkBurst(at: CGPoint(x: things[i].x * sz.width, y: things[i].y * sz.height), count: 24, speed: 0.3, hearts: false)
            } else if a > 1.15 {
                things[i].state = 2; things[i].doneAt = t
                r.missed += 1
            }
        }
    }

    private func tunnelFront(_ ctx: inout GraphicsContext, size: CGSize, live: Live, run: LevelRun?) {
        let w = Double(size.width), h = Double(size.height), m = min(w, h)
        // lights coming up the tunnel
        for o in things where o.kind == .orb {
            let a = (t - o.born) / 6
            let fade = o.state == 0 ? smooth(a / 0.2) * (a > 1 ? max(0, 1 - (a - 1) / 0.15) : 1) : max(0, 1 - (t - o.doneAt) / 0.5)
            guard fade > 0.01 else { continue }
            let rad = m * (0.012 + 0.07 * min(1.1, a) * min(1.1, a)) * (o.state == 1 ? 1 + 2 * (t - o.doneAt) : 1)
            let p = CGPoint(x: o.x * w, y: o.y * h)
            let hue = Color(hue: frac(0.12 + o.seed * 0.5), saturation: 0.55, brightness: 1)
            ctx.fill(Path(ellipseIn: CGRect(x: o.x * w - rad * 2.2, y: o.y * h - rad * 2.2, width: rad * 4.4, height: rad * 4.4)),
                     with: .radialGradient(Gradient(colors: [Color.white.opacity(0.9 * fade), hue.opacity(0.55 * fade), hue.opacity(0)]),
                                           center: p, startRadius: 0, endRadius: rad * 2.2))
        }
        if live.mode == .reading || run != nil {
            let c = CGPoint(x: cx * w, y: cy * h)
            let hidden = run.map { $0.level.hidden && !$0.won } ?? false
            FocusColor.ring(&ctx, at: c, radius: m * 0.1, F: run?.won == true ? 1 : live.F, fill: fillShown, showArc: !hidden)
            if live.steering {
                let d = 7.0
                ctx.fill(Path(ellipseIn: CGRect(x: Double(c.x) - d / 2, y: Double(c.y) - d / 2, width: d, height: d)),
                         with: .color(FocusColor.color(live.F, opacity: 0.95)))
            }
        }
        guard let r = run else { return }
        var s = ""
        if r.level.orbs > 0 { s = "Lights \(r.collected) of \(r.level.orbs)" }
        else if r.level.n == 3 && r.returns > 0 { s = r.returns == 1 ? "1 return" : "\(r.returns) returns" }
        caption(&ctx, size: size, levelCaption(r, fallback: s))
    }

    // MARK: balloon

    // Lift-off and flight run on your focus and your eyes, live. Focus heats the burner: hot air
    // lifts the balloon, and when focus slips the air cools and it settles back toward the grass.
    // Reach the top of the climb and it lifts off. From then on deep focus is forward speed, and
    // the balloon goes where you look, so you steer it to the lanterns and through the gates.
    private func stepBalloon(dt: Double, F: Double, reading: Bool, surge: Double, engine: Engine,
                             run: LevelRun?, field: VoidField, sz: CGSize) {
        let heatWant = reading ? cl((F - 0.4) / 0.45) : 0
        heat += (heatWant - heat) * min(1, dt / 0.7)
        if !aloft {
            lift = cl(lift + (heat - 0.5) * 0.45 * dt)
            if lift >= 1 {
                aloft = true; liftedAt = t
                var g = Engine.Guide(); g.eyesLead = true; g.wander = 0.5
                engine.setGuide(g)
                Soundscape.shared.cleared()
                field.bloom()
            }
            speed += (0 - speed) * min(1, dt / 1.2)
        } else {
            let want = reading ? cl((F - 0.45) / 0.4) + 0.4 * surge : 0
            speed += (want - speed) * min(1, dt / 0.9)
            dist += speed * dt * 25
            aloftTime += dt
            // it climbs as it flies; low focus lets it sink a little, never to the ground
            let altWant = (0.3 + 0.7 * cl(dist / 3000)) * (0.4 + 0.6 * heat)
            alt += (altWant - alt) * min(1, dt / 5)
        }
        liftShown += (lift - liftShown) * min(1, dt / 0.4)
        scroll += speed * dt
        let vx = (cx - lastX) / dt
        lean += (cl(vx * 0.6, -0.25, 0.25) - lean) * min(1, dt / 0.4)
        lastX = cx

        guard let r = run, aloft, !r.won else { return }
        // lanterns and gates float in from ahead, spaced over the flight
        let total = r.level.lanterns + r.level.gates
        if total > 0 && spawnedLanterns + spawnedGates < total && aloftTime >= nextSpawn {
            nextSpawn = aloftTime + max(6, r.level.fill * 0.7 / Double(total))
            let gatesDue = r.level.gates > 0 && Double(spawnedGates) / Double(r.level.gates) <= Double(spawnedLanterns) / Double(max(1, r.level.lanterns))
            if (gatesDue || spawnedLanterns >= r.level.lanterns) && spawnedGates < r.level.gates {
                spawnedGates += 1
                things.append(Thing(kind: .gate, x: 1.15, y: Double.random(in: 0.28...0.62), born: t, seed: Double.random(in: 0...1)))
            } else {
                spawnedLanterns += 1
                things.append(Thing(kind: .lantern, x: 1.1, y: Double.random(in: 0.22...0.66), born: t, seed: Double.random(in: 0...1)))
            }
        }
        let R = Double(min(sz.width, sz.height)) * 0.11
        let drift = dt * (0.035 + 0.13 * speed)
        for i in things.indices where things[i].kind != .orb && things[i].state == 0 {
            let oldX = things[i].x
            things[i].x -= drift
            // wind from tension pushes them up and down, so they're harder to meet
            things[i].y = cl(things[i].y + gust * 0.05 * dt * sin(t * 0.8 + things[i].seed * 6), 0.18, 0.72)
            switch things[i].kind {
            case .lantern:
                let d = hypot((things[i].x - cx) * sz.width, (things[i].y - cy) * sz.height)
                if d < R * 1.25 {
                    things[i].state = 1; things[i].doneAt = t; r.collected += 1; gotLanterns += 1
                    Soundscape.shared.steer()
                    sparkBurst(at: CGPoint(x: things[i].x * sz.width, y: things[i].y * sz.height), count: 20, speed: 0.25, hearts: false)
                } else if things[i].x < -0.1 {
                    things[i].state = 2; things[i].doneAt = t; r.missed += 1
                }
            case .gate:
                if oldX >= cx && things[i].x < cx {
                    // passing the balloon: it has to be inside the opening
                    if abs(cy - things[i].y) < 0.085 {
                        things[i].state = 1; r.collected += 1; gotGates += 1
                        Soundscape.shared.cleared()
                    } else {
                        things[i].state = 2; r.missed += 1
                    }
                    things[i].doneAt = t
                }
            case .orb: break
            }
        }
    }

    /// The sky's colours for a level: dusk, sunrise or night.
    private func skyColors(_ run: LevelRun?) -> (Color, Color, Color) {
        let hi = smooth(alt)
        let n = run?.level.n ?? 0
        if n == 18 {
            return (Color(red: 0.01, green: 0.02, blue: 0.07), Color(red: 0.04, green: 0.06, blue: 0.16), Color(red: 0.10, green: 0.12, blue: 0.26))
        }
        if n == 9 {
            return (Color(red: mix(0.18, 0.06, hi), green: mix(0.20, 0.08, hi), blue: mix(0.42, 0.24, hi)),
                    Color(red: mix(0.86, 0.42, hi), green: mix(0.52, 0.32, hi), blue: mix(0.50, 0.48, hi)),
                    Color(red: 1.0, green: mix(0.78, 0.58, hi), blue: mix(0.46, 0.44, hi)))
        }
        return (Color(red: mix(0.10, 0.03, hi), green: mix(0.10, 0.03, hi), blue: mix(0.30, 0.14, hi)),
                Color(red: mix(0.30, 0.08, hi), green: mix(0.24, 0.08, hi), blue: mix(0.52, 0.26, hi)),
                Color(red: mix(0.96, 0.30, hi), green: mix(0.62, 0.22, hi), blue: mix(0.44, 0.42, hi)))
    }

    private func balloonWorld(_ ctx: inout GraphicsContext, size: CGSize, run: LevelRun?) {
        let w = Double(size.width), h = Double(size.height)
        let (top, mid, low) = skyColors(run)
        var sky = ctx
        sky.opacity = 0.92
        sky.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .linearGradient(Gradient(stops: [.init(color: top, location: 0), .init(color: mid, location: 0.55),
                                                        .init(color: low, location: 1)]),
                                       startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
        // stars up high, and always on the night flight, with a slow shimmer
        let night = run?.level.n == 18
        let starA = night ? 0.9 : cl((alt - 0.45) / 0.4)
        if starA > 0.01 {
            for i in 0..<80 {
                let sx = frac(Double(i) * 0.6180339 + 0.11) * w
                let sy = frac(Double(i) * 0.4142135 + 0.37) * h * 0.8
                let tw = 0.65 + 0.35 * sin(t * 0.7 + Double(i) * 1.7)
                let r = 0.6 + 1.2 * frac(Double(i) * 0.7548)
                ctx.fill(Path(ellipseIn: CGRect(x: sx - r, y: sy - r, width: r * 2, height: r * 2)),
                         with: .color(Palette.foam.opacity(0.75 * starA * tw)))
            }
        }
        // clouds in three layers; nearer ones pass faster and fall away faster as you climb
        for layer in 0..<3 {
            let depth = [0.35, 0.65, 1.0][layer]
            let count = [6, 5, 4][layer]
            for i in 0..<count {
                let seed = Double(layer * 10 + i)
                let span = w * 1.6
                var x = (frac(seed * 0.381966 + 0.2) * span - scroll * 140 * depth).truncatingRemainder(dividingBy: span)
                if x < 0 { x += span }
                let px = x - w * 0.3
                var y = (frac(seed * 0.5698 + 0.13) * 1.4 - 0.3 + alt * 1.1 * depth + liftShown * 0.25 * depth).truncatingRemainder(dividingBy: 1.6)
                if y < 0 { y += 1.6 }
                let sc = (0.55 + 0.6 * depth) * (0.8 + 0.4 * frac(seed * 0.91)) * min(w, h) / 400
                cloud(&ctx, at: CGPoint(x: px, y: (y - 0.3) * h), scale: sc, alpha: (night ? 0.08 : 0.18) + (night ? 0.12 : 0.32) * depth)
            }
        }
        // rolling hills under the basket that fall away as it lifts and climbs
        let R = min(w, h) * 0.11
        let groundY = cy * h + 1.95 * R + liftShown * h * 0.3 + max(0, alt - 0.03) * h * 1.6
        if groundY < h + 40 {
            for k in 0..<2 {
                let kk = Double(k)
                var hill = Path()
                let gy = groundY + kk * 34
                let off = scroll * (90 + 70 * kk)
                hill.move(to: CGPoint(x: 0, y: h + 10))
                var x = 0.0
                while x <= w + 8 {
                    let u = (x + off) / w
                    hill.addLine(to: CGPoint(x: x, y: gy - 22 * sin(u * 5.1 + kk * 2) - 14 * sin(u * 11.3 + 1 + kk) - (k == 0 ? 18 : 0)))
                    x += 8
                }
                hill.addLine(to: CGPoint(x: w, y: h + 10))
                hill.closeSubpath()
                let c1 = Color(red: mix(0.12, 0.07, kk), green: mix(0.22, 0.13, kk), blue: mix(0.28, 0.20, kk))
                ctx.fill(hill, with: .linearGradient(Gradient(colors: [c1, Color(red: 0.03, green: 0.05, blue: 0.10)]),
                                                     startPoint: CGPoint(x: 0, y: gy - 40), endPoint: CGPoint(x: 0, y: h)))
            }
            let sh = cl(1 - liftShown * 1.4 - alt * 3)
            if sh > 0.01 {
                let sw = R * (1.3 - 0.4 * liftShown)
                ctx.fill(Path(ellipseIn: CGRect(x: cx * w - sw / 2, y: groundY + 10, width: sw, height: sw * 0.18)),
                         with: .color(Color.black.opacity(0.35 * sh)))
            }
        }
    }

    private func cloud(_ ctx: inout GraphicsContext, at p: CGPoint, scale s: Double, alpha: Double) {
        let puffs: [(Double, Double, Double)] = [(-60, 6, 34), (-26, -14, 44), (14, -22, 52), (54, -4, 40), (86, 10, 28), (10, 12, 46)]
        for (dx, dy, r) in puffs {
            let c = CGPoint(x: Double(p.x) + dx * s, y: Double(p.y) + dy * s)
            let rr = r * s
            ctx.fill(Path(ellipseIn: CGRect(x: Double(c.x) - rr, y: Double(c.y) - rr, width: rr * 2, height: rr * 2)),
                     with: .radialGradient(Gradient(colors: [Color.white.opacity(alpha), Color.white.opacity(alpha * 0.55), Color.white.opacity(0)]),
                                           center: CGPoint(x: Double(c.x) - rr * 0.2, y: Double(c.y) - rr * 0.3), startRadius: 0, endRadius: rr))
        }
    }

    private func balloonFront(_ ctx: inout GraphicsContext, size: CGSize, live: Live, run: LevelRun?) {
        let w = Double(size.width), h = Double(size.height)
        let R = min(w, h) * 0.11
        let calmGlow = run?.level.n == 18 ? 0.35 + 0.65 * cl(live.mellow * 1.5) : 1

        // lanterns and gates
        for o in things where o.kind != .orb {
            let fade = o.state == 0 ? 1 : max(0, 1 - (t - o.doneAt) / 0.6)
            guard fade > 0.01 else { continue }
            let p = CGPoint(x: o.x * w, y: o.y * h + sin(t * 1.1 + o.seed * 9) * 4)
            if o.kind == .lantern {
                let lr = R * 0.32 * (o.state == 1 ? 1 + 1.5 * (t - o.doneAt) : 1)
                ctx.fill(Path(ellipseIn: CGRect(x: Double(p.x) - lr * 3, y: Double(p.y) - lr * 3, width: lr * 6, height: lr * 6)),
                         with: .radialGradient(Gradient(colors: [Palette.amber.opacity(0.55 * fade * calmGlow), Palette.amber.opacity(0)]),
                                               center: p, startRadius: 0, endRadius: lr * 3))
                let body = Path(roundedRect: CGRect(x: Double(p.x) - lr * 0.6, y: Double(p.y) - lr * 0.8, width: lr * 1.2, height: lr * 1.6), cornerRadius: lr * 0.45)
                ctx.fill(body, with: .linearGradient(Gradient(colors: [Color(red: 1, green: 0.9, blue: 0.6).opacity(fade), Palette.amber.opacity(fade), Palette.alert.opacity(0.9 * fade)]),
                                                     startPoint: CGPoint(x: Double(p.x), y: Double(p.y) - lr * 0.8), endPoint: CGPoint(x: Double(p.x), y: Double(p.y) + lr * 0.8)))
            } else {
                // a gate: two glowing posts with the opening between them
                let gh = 0.085 * h
                let col = o.state == 1 ? FocusColor.color(1) : (o.state == 2 ? Palette.mist : Palette.teal)
                for sgn in [-1.0, 1.0] {
                    let py = Double(p.y) + sgn * gh
                    let post = Path(roundedRect: CGRect(x: Double(p.x) - 4, y: sgn < 0 ? py - R * 0.9 : py, width: 8, height: R * 0.9), cornerRadius: 4)
                    ctx.fill(post, with: .color(col.opacity(0.85 * fade)))
                    ctx.fill(Path(ellipseIn: CGRect(x: Double(p.x) - 9, y: py - 9, width: 18, height: 18)),
                             with: .radialGradient(Gradient(colors: [Color.white.opacity(0.9 * fade), col.opacity(0)]),
                                                   center: CGPoint(x: Double(p.x), y: py), startRadius: 0, endRadius: 9))
                }
                var beam = Path()
                beam.move(to: CGPoint(x: Double(p.x), y: Double(p.y) - gh)); beam.addLine(to: CGPoint(x: Double(p.x), y: Double(p.y) + gh))
                ctx.stroke(beam, with: .color(col.opacity(0.18 * fade)), style: StrokeStyle(lineWidth: 2, dash: [4, 6]))
            }
        }

        // the envelope's centre sits on the centre target, so your eyes stay locked on it
        let bob = (aloft || liftShown > 0.05 ? 1.0 : 0.0) * sin(t * 0.9) * R * 0.04
        let c = CGPoint(x: cx * w, y: cy * h + bob)
        let tilt = lean + (aloft ? 0.05 * speed : 0) + gust * 0.08 * sin(t * 1.3)
        FocusColor.ring(&ctx, at: c, radius: R * 1.55, F: run?.won == true ? 1 : live.F, fill: fillShown, glow: 0.06)

        var g = ctx
        g.translateBy(x: c.x, y: c.y)
        g.rotate(by: .radians(tilt))
        // the burner's flame brightens with your focus, live, and never flickers
        let burn = cl(0.1 + 0.9 * heat)
        g.fill(Path(ellipseIn: CGRect(x: -R * 0.35, y: R * 0.9, width: R * 0.7, height: R * 0.55)),
               with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.95, blue: 0.75).opacity(0.85 * burn), Palette.amber.opacity(0.6 * burn), Palette.alert.opacity(0.2 * burn), .clear]),
                                     center: CGPoint(x: 0, y: R * 1.22), startRadius: 0, endRadius: R * 0.42))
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

        let env = envelope(R)
        g.fill(env, with: .radialGradient(Gradient(colors: [Color(red: 0.80, green: 1.0, blue: 0.95), Palette.teal, Color(red: 0.10, green: 0.42, blue: 0.48)]),
                                          center: CGPoint(x: -R * 0.35, y: -R * 0.45), startRadius: 0, endRadius: R * 2))
        var stripes = g
        stripes.clip(to: env)
        let widths: [Double] = [0.0, 0.55, 1.1, 1.6, 2.05, 2.5]
        for i in stride(from: 0, to: widths.count - 1, by: 2) {
            var lune = Path()
            let a = widths[i] * R, b = widths[i + 1] * R
            lune.addEllipse(in: CGRect(x: -b / 2, y: -R * 1.05, width: b, height: R * 2.4))
            if a > 0 { lune.addEllipse(in: CGRect(x: -a / 2, y: -R * 1.05, width: a, height: R * 2.4)) }
            stripes.fill(lune, with: .color(Palette.amber.opacity(0.85)), style: FillStyle(eoFill: true))
        }
        stripes.fill(Path(CGRect(x: -R * 1.2, y: R * 0.12, width: R * 2.4, height: R * 0.12)), with: .color(Palette.current.opacity(0.8)))
        // the burner's warmth lights the inside of the envelope from below
        stripes.fill(env, with: .radialGradient(Gradient(colors: [Palette.amber.opacity(0.35 * burn), .clear]),
                                                center: CGPoint(x: 0, y: R * 1.1), startRadius: 0, endRadius: R * 1.4))
        stripes.fill(env, with: .radialGradient(Gradient(colors: [Color.white.opacity(0.28), Color.clear, Color.black.opacity(0.5)]),
                                                center: CGPoint(x: -R * 0.4, y: -R * 0.5), startRadius: 0, endRadius: R * 1.9))
        g.stroke(env, with: .color(Color.black.opacity(0.25)), lineWidth: 1)

        var s: String
        if !aloft {
            s = liftShown < 0.02 ? "Focus to heat the burner" : (heat > 0.5 ? "Rising · \(Int(liftShown * 100))%" : "Cooling · \(Int(liftShown * 100))%")
        } else if t - liftedAt < 3 {
            s = "Lift-off! Look where you want to fly."
        } else {
            s = String(format: "%.1f km · %d m up", dist / 1000, Int(150 + alt * 1800))
            if let r = run, r.level.collectibles > 0 {
                var parts: [String] = []
                if r.level.lanterns > 0 { parts.append("Lanterns \(gotLanterns) of \(r.level.lanterns)") }
                if r.level.gates > 0 { parts.append("Gates \(gotGates) of \(r.level.gates)") }
                s = parts.joined(separator: " · ")
            }
            if speed < 0.08 { s = "Hovering · " + s }
        }
        caption(&ctx, size: size, levelCaption(run, fallback: s))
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

    // The heart follows the original ask: deeper concentration expands it, live, until it fully
    // expands, and then it bursts. Its size is how deep your focus is right now, scaled by how long
    // you've held it deep: deep focus held fills it to full size, and a slip shrinks it straight
    // back, though it keeps most of what you built. At full size and full focus it bursts.
    private func stepHeart(dt: Double, F: Double, reading: Bool, hr: Double, run: LevelRun?, field: VoidField) {
        let secs = run?.level.heartSeconds ?? 30
        let d = reading ? cl((F - 0.35) / 0.5) : 0
        depthShown += (d - depthShown) * min(1, dt / 0.35)
        if t >= restUntil {
            if depthShown > 0.6 { charge += dt / secs * (depthShown - 0.6) / 0.4 }
            else if depthShown < 0.4 { charge -= dt / (secs * 3) }
            charge = cl(charge)
            size = depthShown * (0.55 + 0.45 * charge)
            if charge >= 1 && size >= 0.985 && !(run?.won ?? false) {
                burstAt = t
                restUntil = t + 3
                charge = 0
                run?.bursts += 1
                Soundscape.shared.cleared()
                field.bloom()
                field.reward(seconds: 6)
                burstC = heartC
                sparkBurst(at: heartC, count: 120, speed: 0.6, hearts: true)
                sizeShown = 0
                size = 0
            }
        } else {
            size = 0
        }
        sizeShown += (size - sizeShown) * min(1, dt / 0.25)
        beat += dt * hr / 60
        beat -= floor(beat)
    }

    private func heartGlow(_ ctx: inout GraphicsContext, size: CGSize) {
        let w = Double(size.width), h = Double(size.height), m = min(w, h)
        let c = CGPoint(x: cx * w, y: cy * h)
        ctx.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .radialGradient(Gradient(colors: [Color(red: 0.9, green: 0.15, blue: 0.35).opacity(0.08 + 0.28 * sizeShown), .clear]),
                                       center: c, startRadius: 0, endRadius: m * (0.3 + 0.4 * sizeShown)))
        // the burst's one soft bloom: rises in a fifth of a second, fades over about a second
        let bt = t - burstAt
        if bt >= 0 && bt < 1.4 {
            let a = bt < 0.2 ? bt / 0.2 : exp(-(bt - 0.2) / 0.35)
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.85, blue: 0.88).opacity(0.34 * a), Color(red: 1, green: 0.3, blue: 0.45).opacity(0.12 * a), .clear]),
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

    private func heart(_ ctx: inout GraphicsContext, size: CGSize, live: Live, run: LevelRun?) {
        let w = Double(size.width), h = Double(size.height), m = min(w, h)
        let c = CGPoint(x: cx * w, y: cy * h)
        heartC = c
        let ringR = m * 0.27
        let resting = t < restUntil
        // the ring is the heart's full size; its arc shows how much of the heart you've built
        FocusColor.ring(&ctx, at: c, radius: ringR, F: run?.won == true ? 1 : live.F, fill: resting ? 0 : charge, glow: 0)

        let appear = resting ? 0 : smooth((t - restUntil) / 0.8)
        if appear > 0.001 {
            let s = sizeShown
            let pulse = beat < 0.1 ? beat / 0.1 : exp(-(beat - 0.1) * 6)
            // when it's nearly full it strains a little before it goes
            let strain = s > 0.85 && charge > 0.9 ? (s - 0.85) / 0.15 : 0
            let r = m * (0.05 + 0.2 * s) * (1 + 0.04 * pulse + strain * 0.012 * sin(t * 40)) * appear
            let path = heartPath(center: c, radius: r)
            ctx.fill(Path(ellipseIn: CGRect(x: Double(c.x) - r * 1.8, y: Double(c.y) - r * 1.8, width: r * 3.6, height: r * 3.6)),
                     with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.3, blue: 0.45).opacity(0.25 + 0.3 * s), .clear]),
                                           center: c, startRadius: r * 0.5, endRadius: r * 1.8))
            ctx.fill(path, with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.74, blue: 0.80),
                                                                  Color(red: 0.93, green: 0.15, blue: 0.33),
                                                                  Color(red: 0.42, green: 0.02, blue: 0.14)]),
                                                 center: CGPoint(x: Double(c.x) - r * 0.4, y: Double(c.y) - r * 0.55),
                                                 startRadius: 0, endRadius: r * 1.7))
            var hl = ctx
            hl.addFilter(.blur(radius: r * 0.12))
            hl.fill(Path(ellipseIn: CGRect(x: Double(c.x) - r * 0.62, y: Double(c.y) - r * 0.62, width: r * 0.42, height: r * 0.26)),
                    with: .color(Color.white.opacity(0.35 + 0.2 * strain)))
            ctx.stroke(path, with: .color(Color(red: 1, green: 0.55, blue: 0.65).opacity(0.25 + 0.4 * strain)), lineWidth: 1.5)
            burstR = r
        }

        guard let rn = run else { return }
        var s: String
        if t - burstAt < 2.5 {
            s = rn.bursts >= rn.level.bursts ? "Burst!" : "Burst! \(rn.bursts) of \(rn.level.bursts)"
        } else if sizeShown < 0.05 && charge < 0.02 {
            s = "Focus deeper to grow the heart"
        } else if charge > 0.97 {
            s = "Full. Go deeper still"
        } else {
            s = "Heart \(rn.bursts + 1) of \(rn.level.bursts) · \(Int(charge * 100))%"
        }
        caption(&ctx, size: size, levelCaption(rn, fallback: s))
    }

    // MARK: sparks

    private func sparkBurst(at c: CGPoint, count: Int, speed: Double, hearts: Bool) {
        for i in 0..<count {
            let a = Double.random(in: 0..<(2 * .pi))
            let sp = Double.random(in: 0.35...1.0) * speed
            let kind = hearts && i < 16 ? 2 : (i % 3 == 0 ? 1 : 0)
            sparks.append(Spark(x: Double(c.x) / 1000, y: Double(c.y) / 1000,
                                vx: cos(a) * sp, vy: sin(a) * sp - 0.05,
                                born: t, life: Double.random(in: 1.2...2.6), size: Double.random(in: 2.5...8), kind: kind,
                                spin: Double.random(in: -3...3)))
        }
    }

    /// Sparks are kept in thousands of points, so their speeds read the same on any screen.
    private func drawSparks(_ ctx: inout GraphicsContext) {
        // the heart's shock ring
        let bt = t - burstAt
        if bt >= 0 && bt < 1.2 {
            let rr = burstR + bt * 520
            ctx.stroke(Path(ellipseIn: CGRect(x: Double(burstC.x) - rr, y: Double(burstC.y) - rr, width: rr * 2, height: rr * 2)),
                       with: .color(Color(red: 1, green: 0.7, blue: 0.78).opacity(0.5 * (1 - bt / 1.2))), lineWidth: 3)
        }
        for s in sparks {
            let a = cl(1 - (t - s.born) / s.life)
            let p = CGPoint(x: s.x * 1000, y: s.y * 1000)
            switch s.kind {
            case 2:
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
                         with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.92, blue: 0.85).opacity(a), Color(red: 0.95, green: 0.5, blue: 0.4).opacity(0)]),
                                               center: p, startRadius: 0, endRadius: s.size))
            }
        }
    }
}
