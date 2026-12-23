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
    private var speed = 0.0, dist = 0.0, scroll = 0.0
    private var lean = 0.0, lastX = 0.5, gust = 0.0
    private var aloftTime = 0.0, nextSpawn = 0.0, nextObstacle = 0.0
    private var spawnedLanterns = 0, spawnedGates = 0, spawnedObstacles = 0
    private var gotLanterns = 0, gotGates = 0
    /// where the balloon is drawn: on the target, plus any push from bumping into something
    private var pushX = 0.0, pushY = 0.0, bx = 0.0, by = 0.0
    private var popAt = -100.0, safeUntil = 0.0, lastBump = -100.0, holdYSent = -1.0
    private var startT = 0.0

    private struct Thing {
        enum Kind { case lantern, gate, orb, obstacle }
        let kind: Kind
        var x: Double, y: Double
        let born: Double
        let seed: Double
        var state = 0            // 0 waiting, 1 gathered, 2 missed
        var doneAt = 0.0
        var ob: Obstacle = .birds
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
        speed = 0; dist = 0; scroll = 0; lean = 0; lastX = 0.5; gust = 0
        aloftTime = 0; nextSpawn = 0; nextObstacle = 4; spawnedLanterns = 0; spawnedGates = 0; spawnedObstacles = 0
        gotLanterns = 0; gotGates = 0
        pushX = 0; pushY = 0; popAt = -100; safeUntil = 0; lastBump = -100; holdYSent = -1
        startT = t
        spawnedOrbs = 0; readingTime = 0
        things = []
        charge = 0; size = 0; sizeShown = 0; restUntil = 0; burstAt = -100; sparks = []
        cx = 0.5; cy = Engine.homeY
        var g = Engine.Guide()
        if let lv = run?.level {
            g.wander = lv.wander
            switch lv.mode {
            case .balloon:
                // the balloon starts on the ground and the centre rises with it as it fills
                g.holdHome = true; g.holdX = 0.5; g.holdY = PlayScene.groundY
                holdYSent = PlayScene.groundY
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

    /// where the balloon's centre sits on the grass before it lifts, and where it lifts off
    static let groundY = 0.70, liftOffY = 0.45

    // Lift-off and flight run on your focus and your eyes, live. Focus heats the burner: hot air
    // lifts the balloon off the grass, and when focus slips the air cools and it settles back. The
    // ground never moves; the balloon does. Once it's up, deep focus is forward speed and the
    // balloon goes where you look, so you steer it to the lanterns, through the gates and around
    // what's in the way. Early levels only bump the balloon aside; later ones pop it.
    private func stepBalloon(dt: Double, F: Double, reading: Bool, surge: Double, engine: Engine,
                             run: LevelRun?, field: VoidField, sz: CGSize) {
        let w = Double(sz.width), h = Double(sz.height)
        let R = min(w, h) * 0.11
        let heatWant = reading ? cl((F - 0.4) / 0.45) : 0
        heat += (heatWant - heat) * min(1, dt / 0.7)
        if !aloft {
            lift = cl(lift + (heat - 0.5) * 0.45 * dt)
            // the centre target rises with the balloon, so your eyes stay on it as it climbs
            let hy = mix(PlayScene.groundY, PlayScene.liftOffY, smooth(liftShown))
            if abs(hy - holdYSent) > 0.002 {
                holdYSent = hy
                var g = Engine.Guide(); g.holdHome = true; g.holdX = 0.5; g.holdY = hy
                engine.setGuide(g)
            }
            if lift >= 1 && liftShown > 0.97 {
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
            scroll += speed * dt
        }
        liftShown += (lift - liftShown) * min(1, dt / 0.4)
        let vx = (cx - lastX) / dt
        lean += (cl(vx * 0.6, -0.25, 0.25) - lean) * min(1, dt / 0.4)
        lastX = cx

        // the balloon is drawn on the target, plus the push from anything it has bumped into,
        // which eases away once it's clear
        let relax = exp(-dt / 0.45)
        pushX *= relax; pushY *= relax
        let popped = t - popAt < 2.5
        run?.paused = popped
        bx = cx * w + pushX
        by = cy * h + pushY

        guard let r = run, aloft, !r.won else { return }
        let lv = r.level
        // lanterns and gates float in from ahead, spaced over the flight
        let total = lv.lanterns + lv.gates
        if total > 0 && spawnedLanterns + spawnedGates < total && aloftTime >= nextSpawn {
            nextSpawn = aloftTime + max(6, lv.fill * 0.7 / Double(total))
            let gatesDue = lv.gates > 0 && Double(spawnedGates) / Double(lv.gates) <= Double(spawnedLanterns) / Double(max(1, lv.lanterns))
            if (gatesDue || spawnedLanterns >= lv.lanterns) && spawnedGates < lv.gates {
                spawnedGates += 1
                things.append(Thing(kind: .gate, x: 1.15, y: Double.random(in: 0.28...0.60), born: t, seed: Double.random(in: 0...1)))
            } else {
                spawnedLanterns += 1
                things.append(Thing(kind: .lantern, x: 1.1, y: Double.random(in: 0.22...0.62), born: t, seed: Double.random(in: 0...1)))
            }
        }
        // obstacles, from the place: birds, kites or rock spires
        if lv.obstacles > 0 && spawnedObstacles < lv.obstacles && aloftTime >= nextObstacle {
            nextObstacle = aloftTime + max(4.5, lv.fill * 0.75 / Double(lv.obstacles))
            spawnedObstacles += 1
            let kinds = (lv.place ?? .bigSur).obstacles
            let ob = kinds[Int.random(in: 0..<kinds.count)]
            let y = ob == .spire ? Double.random(in: 0.40...0.56) : Double.random(in: 0.20...0.60)
            things.append(Thing(kind: .obstacle, x: 1.2, y: y, born: t, seed: Double.random(in: 0...1), ob: ob))
        }

        let drift = dt * (0.035 + 0.13 * speed)
        for i in things.indices where things[i].kind != .orb && things[i].state == 0 {
            let oldX = things[i].x
            things[i].x -= drift + (things[i].kind == .obstacle && things[i].ob == .birds ? 0.03 * dt : 0)
            if things[i].kind != .obstacle || things[i].ob != .spire {
                // wind from tension pushes them up and down, so they're harder to meet
                things[i].y = cl(things[i].y + gust * 0.05 * dt * sin(t * 0.8 + things[i].seed * 6), 0.16, 0.64)
            }
            switch things[i].kind {
            case .lantern:
                let d = hypot(things[i].x * w - bx, things[i].y * h - by)
                if d < R * 1.25 && !popped {
                    things[i].state = 1; things[i].doneAt = t; r.collected += 1; gotLanterns += 1
                    Soundscape.shared.steer()
                    sparkBurst(at: CGPoint(x: things[i].x * w, y: things[i].y * h), count: 20, speed: 0.25, hearts: false)
                } else if things[i].x < -0.1 {
                    things[i].state = 2; things[i].doneAt = t; r.missed += 1
                }
            case .gate:
                if oldX * w >= bx && things[i].x * w < bx {
                    if abs(by / h - things[i].y) < 0.085 && !popped {
                        things[i].state = 1; r.collected += 1; gotGates += 1
                        Soundscape.shared.cleared()
                    } else {
                        things[i].state = 2; r.missed += 1
                    }
                    things[i].doneAt = t
                }
            case .obstacle:
                if things[i].x < -0.25 { things[i].state = 2; things[i].doneAt = t }
            case .orb: break
            }
        }

        guard !popped else { return }
        // touching: the envelope is a circle a little below its centre
        let ec = (x: bx, y: by + 0.2 * R), er = 1.05 * R
        var hitSomething = false
        for o in things where o.kind == .obstacle && o.state == 0 {
            let (ox, oy) = obstaclePoint(o, w: w, h: h)
            let rad = obstacleRadius(o, w: w, h: h)
            var dx = ec.x - ox, dy = ec.y - oy
            if o.ob == .spire {
                // a column from its top down to the ground: the nearest point on that line
                let topY = o.y * h + rad, botY = Place.ground * h
                let ny = min(max(ec.y, topY), botY)
                dy = ec.y - ny; dx = ec.x - ox
            }
            let d = max(0.001, hypot(dx, dy))
            let pen = er + rad - d
            guard pen > 0 else { continue }
            hitSomething = true
            if lv.pops {
                if t > safeUntil { popBalloon(r, w: w, h: h); return }
            } else {
                pushX += dx / d * pen
                pushY += dy / d * pen
            }
        }
        // the grass: the basket can't go below it
        let bottom = by + 1.9 * R, gy = Place.ground * h + 4
        if bottom > gy { pushY -= bottom - gy; hitSomething = true }
        if hitSomething && t - lastBump > 0.8 && !lv.pops {
            lastBump = t
            Soundscape.shared.bump()
        }
        bx = cx * w + pushX
        by = cy * h + pushY
    }

    private func popBalloon(_ r: LevelRun, w: Double, h: Double) {
        popAt = t
        safeUntil = t + 4.5
        r.pops += 1
        r.paused = true
        Soundscape.shared.pop()
        sparkBurst(at: CGPoint(x: bx, y: by), count: 46, speed: 0.4, hearts: false)
        pushX = 0; pushY = 0
    }

    private func obstaclePoint(_ o: Thing, w: Double, h: Double) -> (Double, Double) {
        let bob: Double
        switch o.ob {
        case .birds: bob = 6 * sin(t * 1.3 + o.seed * 7)
        case .kite: bob = 10 * sin(t * 0.9 + o.seed * 5)
        case .spire: bob = 0
        }
        return (o.x * w, o.y * h + bob)
    }

    private func obstacleRadius(_ o: Thing, w: Double, h: Double) -> Double {
        let m = min(w, h)
        switch o.ob {
        case .birds: return 0.06 * m
        case .kite: return 0.05 * m
        case .spire: return 0.05 * w
        }
    }

    private func balloonWorld(_ ctx: inout GraphicsContext, size: CGSize, run: LevelRun?) {
        (run?.level.place ?? .bigSur).draw(&ctx, size: size, scroll: scroll, t: t)
    }

    private func drawObstacle(_ ctx: inout GraphicsContext, _ o: Thing, w: Double, h: Double, place: Place) {
        let (x, y) = obstaclePoint(o, w: w, h: h)
        let fade = o.state == 0 ? 1 : max(0, 1 - (t - o.doneAt) / 0.6)
        guard fade > 0.01 else { return }
        let m = min(w, h)
        switch o.ob {
        case .birds:
            // a small flock, wings beating slowly
            let ink = place.night ? Color(red: 0.75, green: 0.78, blue: 0.9) : Color(red: 0.12, green: 0.12, blue: 0.16)
            for k in 0..<4 {
                let ox = x + [0.0, -0.035, 0.03, -0.01][k] * m, oy = y + [0.0, 0.02, 0.025, -0.03][k] * m
                let span = 0.028 * m
                let flap = sin(t * 5 + Double(k) * 1.3 + o.seed * 9)
                var b = Path()
                b.move(to: CGPoint(x: ox - span, y: oy - span * 0.35 * flap))
                b.addQuadCurve(to: CGPoint(x: ox, y: oy), control: CGPoint(x: ox - span * 0.5, y: oy - span * 0.5 * flap - 3))
                b.addQuadCurve(to: CGPoint(x: ox + span, y: oy - span * 0.35 * flap), control: CGPoint(x: ox + span * 0.5, y: oy - span * 0.5 * flap - 3))
                ctx.stroke(b, with: .color(ink.opacity(0.85 * fade)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            }
        case .kite:
            let s = 0.045 * m
            let hue = o.seed
            var k = Path()
            k.move(to: CGPoint(x: x, y: y - s)); k.addLine(to: CGPoint(x: x + s * 0.7, y: y))
            k.addLine(to: CGPoint(x: x, y: y + s * 1.2)); k.addLine(to: CGPoint(x: x - s * 0.7, y: y)); k.closeSubpath()
            ctx.fill(k, with: .linearGradient(Gradient(colors: [Color(hue: hue, saturation: 0.75, brightness: 1).opacity(fade),
                                                                Color(hue: frac(hue + 0.1), saturation: 0.85, brightness: 0.8).opacity(fade)]),
                                              startPoint: CGPoint(x: x - s, y: y - s), endPoint: CGPoint(x: x + s, y: y + s)))
            var sticks = Path()
            sticks.move(to: CGPoint(x: x, y: y - s)); sticks.addLine(to: CGPoint(x: x, y: y + s * 1.2))
            sticks.move(to: CGPoint(x: x - s * 0.7, y: y)); sticks.addLine(to: CGPoint(x: x + s * 0.7, y: y))
            ctx.stroke(sticks, with: .color(Color.black.opacity(0.35 * fade)), lineWidth: 1)
            var tail = Path()
            tail.move(to: CGPoint(x: x, y: y + s * 1.2))
            for j in 1...6 {
                tail.addLine(to: CGPoint(x: x + Double(j) * s * 0.35, y: y + s * 1.2 + Double(j) * s * 0.3 + 5 * sin(t * 3 + Double(j))))
            }
            ctx.stroke(tail, with: .color(Color(hue: frac(hue + 0.5), saturation: 0.7, brightness: 1).opacity(0.8 * fade)), lineWidth: 2)
        case .spire:
            var g = ctx
            g.opacity = fade
            place.chimney(&g, x: x, baseY: Place.ground * h + 10, height: Place.ground * h + 10 - y * h, width: obstacleRadius(o, w: w, h: h), night: place.night)
        }
    }

    private func balloonFront(_ ctx: inout GraphicsContext, size: CGSize, live: Live, run: LevelRun?) {
        let w = Double(size.width), h = Double(size.height)
        let R = min(w, h) * 0.11
        let calmGlow = run?.level.n == 18 ? 0.35 + 0.65 * cl(live.mellow * 1.5) : 1
        let place = run?.level.place ?? .bigSur

        for o in things where o.kind == .obstacle { drawObstacle(&ctx, o, w: w, h: h, place: place) }

        // lanterns and gates
        for o in things where o.kind == .lantern || o.kind == .gate {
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

        // the balloon, unless it has just popped; a new one fades in after
        let pt = t - popAt
        let appear = pt < 2.5 ? 0 : smooth((pt - 2.5) / 0.8)
        let c = CGPoint(x: bx, y: by + (aloft || liftShown > 0.05 ? sin(t * 0.9) * R * 0.04 : 0))
        FocusColor.ring(&ctx, at: c, radius: R * 1.55, F: run?.won == true ? 1 : live.F, fill: fillShown, glow: 0.06)
        if appear > 0.01 {
            var g = ctx
            g.opacity = appear
            g.translateBy(x: c.x, y: c.y)
            g.rotate(by: .radians(lean + (aloft ? 0.05 * speed : 0) + gust * 0.08 * sin(t * 1.3)))
            g.scaleBy(x: 0.85 + 0.15 * appear, y: 0.85 + 0.15 * appear)
            drawBalloon(&g, R: R)
        }

        var s: String
        if pt < 2.5 {
            s = "Popped. A new balloon is on its way."
        } else if !aloft {
            s = liftShown < 0.02 ? "Focus to heat the burner" : (heat > 0.5 ? "Rising · \(Int(liftShown * 100))%" : "Cooling · \(Int(liftShown * 100))%")
        } else if t - liftedAt < 3 {
            s = "Lift-off! Look where you want to fly."
        } else {
            s = String(format: "%.1f km", dist / 1000)
            if let r = run, r.level.collectibles > 0 {
                var parts: [String] = []
                if r.level.lanterns > 0 { parts.append("Lanterns \(gotLanterns) of \(r.level.lanterns)") }
                if r.level.gates > 0 { parts.append("Gates \(gotGates) of \(r.level.gates)") }
                s = parts.joined(separator: " · ")
            }
            if speed < 0.08 { s = "Hovering · " + s }
        }
        if t - startT < 5, let p = run?.level.place { s = p.name }
        caption(&ctx, size: size, levelCaption(run, fallback: s))
    }

    /// The balloon itself, drawn at the origin.
    private func drawBalloon(_ g: inout GraphicsContext, R: Double) {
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
        g.stroke(ropes, with: .color(Palette.foam.opacity(0.55)), lineWidth: 1)
        let basket = Path(roundedRect: CGRect(x: -R * 0.19, y: R * 1.55, width: R * 0.38, height: R * 0.3), cornerRadius: R * 0.05)
        g.fill(basket, with: .linearGradient(Gradient(colors: [Color(red: 0.70, green: 0.50, blue: 0.28), Color(red: 0.36, green: 0.22, blue: 0.11)]),
                                             startPoint: CGPoint(x: -R * 0.19, y: R * 1.55), endPoint: CGPoint(x: R * 0.19, y: R * 1.85)))
        var weave = Path()
        for k in 1...3 {
            let y = R * (1.55 + 0.075 * Double(k))
            weave.move(to: CGPoint(x: -R * 0.19, y: y)); weave.addLine(to: CGPoint(x: R * 0.19, y: y))
        }
        g.stroke(weave, with: .color(Color.black.opacity(0.25)), lineWidth: 0.8)

        let env = envelope(R)
        g.fill(env, with: .radialGradient(Gradient(colors: [Color(red: 0.85, green: 1.0, blue: 0.96), Palette.teal, Color(red: 0.06, green: 0.36, blue: 0.44)]),
                                          center: CGPoint(x: -R * 0.35, y: -R * 0.45), startRadius: 0, endRadius: R * 2))
        var stripes = g
        stripes.clip(to: env)
        // gores in three colours: teal, coral and gold, like a real envelope's panels
        let widths: [Double] = [0.0, 0.45, 0.9, 1.35, 1.8, 2.25, 2.7]
        let panel: [Color] = [Palette.amber, Color(red: 0.95, green: 0.42, blue: 0.40), Palette.amber]
        var j = 0
        for i in stride(from: 0, to: widths.count - 1, by: 2) {
            var lune = Path()
            let a = widths[i] * R, b = widths[i + 1] * R
            lune.addEllipse(in: CGRect(x: -b / 2, y: -R * 1.05, width: b, height: R * 2.4))
            if a > 0 { lune.addEllipse(in: CGRect(x: -a / 2, y: -R * 1.05, width: a, height: R * 2.4)) }
            stripes.fill(lune, with: .color(panel[j % panel.count].opacity(0.88)), style: FillStyle(eoFill: true))
            j += 1
        }
        stripes.fill(Path(CGRect(x: -R * 1.2, y: R * 0.12, width: R * 2.4, height: R * 0.12)), with: .color(Palette.current.opacity(0.8)))
        stripes.fill(env, with: .radialGradient(Gradient(colors: [Palette.amber.opacity(0.35 * burn), .clear]),
                                                center: CGPoint(x: 0, y: R * 1.1), startRadius: 0, endRadius: R * 1.4))
        stripes.fill(env, with: .radialGradient(Gradient(colors: [Color.white.opacity(0.32), Color.clear, Color.black.opacity(0.5)]),
                                                center: CGPoint(x: -R * 0.4, y: -R * 0.5), startRadius: 0, endRadius: R * 1.9))
        g.stroke(env, with: .color(Color.black.opacity(0.25)), lineWidth: 1)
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
