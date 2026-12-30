import SwiftUI
import UIKit

fileprivate func cl(_ x: Double, _ a: Double = 0, _ b: Double = 1) -> Double { min(b, max(a, x)) }
fileprivate func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
fileprivate func smooth(_ t: Double) -> Double { let x = cl(t); return x * x * (3 - 2 * x) }
fileprivate func frac(_ x: Double) -> Double { x - floor(x) }

/// The three ways to play. All of them read the same focus and calm from your eyes and face and
/// keep the same sound, and the thing you look at always sits on the centre target, so the focus
/// lock and steering with your eyes work the same everywhere.
enum PlayMode: String, CaseIterable, Identifiable {
    case tunnel, balloon, heart, tree
    var id: String { rawValue }

    var title: String {
        switch self {
        case .tunnel: return "Tunnel"
        case .balloon: return "Balloon"
        case .heart: return "Heart"
        case .tree: return "Tree"
        }
    }

    var icon: String {
        switch self {
        case .tunnel: return "circle.circle"
        case .balloon: return "balloon.fill"
        case .heart: return "heart.fill"
        case .tree: return "tree.fill"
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
    /// `fill` is the live focus meter: a closed, full circle at full focus. `progress`, if given,
    /// is a faint thin track just outside it for how far the game has come, until each game shows
    /// that in its own scene.
    static func ring(_ ctx: inout GraphicsContext, at c: CGPoint, radius r: Double, F: Double, fill: Double,
                     glow: Double = 0.1, width: Double = 4, showArc: Bool = true, progress: Double? = nil) {
        if let pr = progress, pr > 0.002 {
            let rr = r * 1.2
            var track = Path()
            let steps = 72, sweep = min(1, pr) * 2 * Double.pi
            for i in 0...steps {
                let a = -Double.pi / 2 + sweep * Double(i) / Double(steps)
                let p = CGPoint(x: Double(c.x) + rr * cos(a), y: Double(c.y) + rr * sin(a))
                if i == 0 { track.move(to: p) } else { track.addLine(to: p) }
            }
            ctx.stroke(track, with: .color(Color(red: 0.92, green: 0.9, blue: 1).opacity(0.38)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
        }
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
    /// where the thing you look at is drawn right now, and how far it reaches up and down from
    /// there, as fractions of the screen's height, so text can keep clear of it
    private(set) var targetY = Engine.homeY, reach = 0.06
    /// the focus meter, 0 to 1, shown by the ring; the scene's intensity follows it
    private(set) var meterShown = 0.0
    /// when the game's finish began, while it plays and settles
    private var finishAt: Double?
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
    /// how far through the flight the painted world is, 0 to 1; it only goes forward
    private var flightP = 0.0
    /// The space around a place's sacred landmark (the Big Buddha at Koh Samui), in 0 to 1
    /// screen units, while it's on screen or about to be. Out of respect nothing passes in front
    /// of it: lanterns, gates, birds, kites, sparks, text and the balloon all keep out.
    private(set) var statueZone: CGRect? = nil
    private var statueLift = 0.0
    private var spawnedLanterns = 0, spawnedGates = 0, spawnedObstacles = 0
    private var gotLanterns = 0, gotGates = 0
    /// where the balloon is drawn: on the target, plus any push from bumping into something
    private var pushX = 0.0, pushY = 0.0, bx = 0.0, by = 0.0
    private var popAt = -100.0, safeUntil = 0.0, lastBump = -100.0, holdYSent = -1.0, holdXSent = -1.0
    /// how high calm has carried the balloon, 0 low to 1 high
    private var carryAlt = 0.0
    private var startT = 0.0

    private struct Thing {
        enum Kind { case lantern, gate, orb, obstacle, star, mote }
        let kind: Kind
        var x: Double, y: Double
        let born: Double
        let seed: Double
        var state = 0            // 0 waiting, 1 gathered, 2 missed
        var doneAt = 0.0
        var ob: Obstacle = .birds
        var vx = 0.0, vy = 0.0
    }
    private var things: [Thing] = []

    // tunnel lights
    private var spawnedOrbs = 0
    private var readingTime = 0.0
    // Soft Gaze: how much of the frost has melted
    private var melt = 0.0
    // Constellation: the stars lit so far, in order, and the hold on the one showing
    private var starsLit: [CGPoint] = []
    private var dwell = 0.0
    // Quiet Mind: how dark the light has gone
    private var dark = 0.0
    // Energy Centers: the centre the light is in (fractional for the climb), the one calling,
    // and how full it is
    private var energy = 0.0, energyShown = 0.0
    private var centerLit = 0, callIdx = 0, callFill = 0.0
    private var guideY = -1.0
    static let callOrder = [2, 5, 0, 7, 3, 6, 1, 4]
    // Golden Hour's lead balloon
    private var leadX = 0.62, leadY = 0.4, near = false, leadDrop = 0.0
    // Sea Breeze: the breeze pushing the balloon, -1 to 1
    private var breeze = 0.0

    // heart
    private var beads = 0, petalsOpen = 0, petalProg = 0.0, motesIn = 0
    /// Breath Wave: which ten-second breath this is, and the focus held through it
    private var breathIdx = -1, breathSum = 0.0, breathN = 0.0
    private var waves: [Double] = []
    private var nextWave = 0.0, twinA = 0.0
    private var charge = 0.0, size = 0.0, sizeShown = 0.0
    private var restUntil = 0.0, burstAt = -100.0
    private var beat = 0.0
    private var heartC = CGPoint.zero
    private var burstC = CGPoint.zero
    private var burstR = 0.0

    private struct Spark { var x, y, vx, vy: Double; let born, life, size: Double; let kind: Int; let spin: Double }
    private var sparks: [Spark] = []

    private func reset(_ engine: Engine, run: LevelRun?) {
        fillShown = 0; meterShown = 0; finishAt = nil; lastReturns = 0; wonSeen = false; wonT = -100; depthShown = 0
        heat = 0; lift = 0; liftShown = 0; aloft = false; liftedAt = -100
        speed = 0; dist = 0; scroll = 0; lean = 0; lastX = 0.5; gust = 0; flightP = 0; statueZone = nil; statueLift = 0
        aloftTime = 0; nextSpawn = 0; nextObstacle = 4; spawnedLanterns = 0; spawnedGates = 0; spawnedObstacles = 0
        gotLanterns = 0; gotGates = 0
        pushX = 0; pushY = 0; popAt = -100; safeUntil = 0; lastBump = -100; holdYSent = -1; holdXSent = -1; carryAlt = 0
        startT = t
        spawnedOrbs = 0; readingTime = 0
        melt = 0; starsLit = []; dwell = 0; dark = 0
        energy = 0; energyShown = 0; centerLit = 0; callIdx = 0; callFill = 0; guideY = -1
        breathIdx = -1; breathSum = 0; breathN = 0
        leadX = 0.62; leadY = 0.4; near = false; breeze = 0; leadDrop = 0
        beads = 0; petalsOpen = 0; petalProg = 0; motesIn = 0; waves = []; nextWave = 2; twinA = 0
        things = []
        dust = []; clouds = []; fall = 0; diving = run?.level.game == .dive
        inflow = []; inflowAt = -1; gathered = 0
        charge = 0; size = 0; sizeShown = 0; restUntil = 0; burstAt = -100; sparks = []
        cx = 0.5; cy = Engine.homeY
        var g = Engine.Guide()
        if let lv = run?.level {
            g.wander = lv.wander
            switch lv.mode {
            case .balloon:
                // the balloon starts on the ground and the centre rises with it as it fills
                g.holdHome = true; g.holdX = 0.5; g.holdY = PlayScene.groundY(run?.level.place)
                holdYSent = PlayScene.groundY(run?.level.place)
            case .tunnel:
                switch lv.game {
                case .orbs, .constellation, .call: g.eyesLead = true
                case .dive:
                    // no steering: the light far below stays where it is and you fall toward it
                    g.holdHome = true; g.holdX = 0.5; g.holdY = Engine.homeY; g.wander = 0
                case .rise, .climb:
                    g.holdHome = true; g.holdX = 0.5; g.holdY = PlayScene.centerY[0]
                    guideY = PlayScene.centerY[0]
                default: break
                }
            case .heart:
                // the heart stays at the center in every Heartbeat game; Open Heart barely moves
                g.wander = lv.game == .gather ? 0 : 0.3 * lv.wander
            case .tree:
                resetTree(lv, &g)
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

        // the ring is the focus meter: it glides with focus, full and closed at full focus, and
        // everything else (light, color, motion, sound) rises and falls with it. At a win it closes.
        let meterWant = (run?.won ?? false) ? 1 : (reading ? FocusColor.display(F) : 0)
        meterShown += (meterWant - meterShown) * min(1, dt / 0.3)
        if meterWant >= 1 && meterShown > 0.985 { meterShown = 1 }
        // the game's progress, shown faintly outside the ring
        let want = run.map { $0.won ? 1 : $0.progress } ?? FocusColor.display(F)
        fillShown += (want - fillShown) * min(1, dt / (run == nil ? 0.25 : 0.6))
        if want >= 1 && fillShown > 0.985 { fillShown = 1 }
        flightP = max(flightP, run == nil ? 0 : fillShown)
        statueZone = nil
        if mode == .balloon, let place = run?.level.place {
            let w = max(1, Double(sz.width)), h = max(1, Double(sz.height))
            // from just before it comes in at the right to just after it leaves at the left
            let ahead = place.keepClear(w: w, h: h, progress: min(1, flightP + 0.06), scroll: scroll)
            let now = place.keepClear(w: w, h: h, progress: flightP, scroll: scroll)
            if let a = now ?? ahead {
                let b = (now != nil && ahead != nil) ? now!.union(ahead!) : a
                statueZone = CGRect(x: Double(b.minX) / w - 0.10, y: Double(b.minY) / h - 0.07,
                                    width: Double(b.width) / w + 0.20, height: Double(b.height) / h + 0.10)
            }
        }
        if let r = run, r.won, !wonSeen { wonSeen = true; wonT = t }
        if let r = run, r.returns > lastReturns {
            lastReturns = r.returns
            if !(statueZone?.contains(CGPoint(x: cx, y: cy)) ?? false) {
                sparkBurst(at: CGPoint(x: cx * sz.width, y: cy * sz.height), count: 18, speed: 0.25, hearts: false)
            }
            Soundscape.shared.steer()
        }

        // tension stirs the wind on windy levels
        let tense = live.verdict == .tense || live.verdict == .restless
        gust += (((run?.level.wind ?? false) && tense ? 1.0 : 0.0) - gust) * min(1, dt / 1.5)

        switch mode {
        case .balloon: stepBalloon(dt: dt, F: F, reading: reading, surge: live.surge, engine: engine, run: run, field: field, sz: sz)
        case .heart: stepHeart(dt: dt, F: F, reading: reading, hr: live.hrConf > 0.15 && live.hr > 35 && live.hr < 180 ? live.hr : 60,
                               run: run, field: field)
        case .tunnel: stepTunnel(dt: dt, F: F, reading: reading, mellow: live.verdict == .mellow, engine: engine, run: run, field: field, sz: sz)
        case .tree: stepTree(dt: dt, F: F, reading: reading, tense: tense, run: run, field: field, sz: sz, engine: engine)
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
        if mode == .heart { heartGlow(&ctx, size: size, run: run) }
        if mode == .tree { treeBack(&ctx, size: size) }
        if mode == .tunnel && run?.level.game == .dive { diveBack(&ctx, size: size, run: run) }
        // the scene is at its brightest and richest at full focus and softens as focus slips
        if mode != .tunnel {
            let veil = 0.32 * (1 - meterShown)
            if veil > 0.005 {
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.02, green: 0.02, blue: 0.06).opacity(veil)))
            }
        }
    }

    /// The finish every game shares, on top of its own: one slow swell of light from what you were
    /// looking at, then the light settles to stillness. One swell, never a flash.
    private func finishGlow(_ ctx: inout GraphicsContext, size: CGSize, run: LevelRun?) {
        guard let r = run, r.won else { finishAt = nil; return }
        if finishAt == nil { finishAt = t }
        let e = t - (finishAt ?? t)
        let w = Double(size.width), h = Double(size.height), m = min(w, h)
        let c = r.level.mode == .balloon ? CGPoint(x: bx, y: by) : CGPoint(x: cx * w, y: cy * h)
        // the swell rises over a second and a half and fades over two more
        let swell = e < 1.5 ? smooth(e / 1.5) : max(0, 1 - (e - 1.5) / 2.0)
        if swell > 0.01 {
            let rad = m * (0.25 + 0.55 * smooth(min(1, e / 3)))
            ctx.fill(Path(ellipseIn: CGRect(x: Double(c.x) - rad, y: Double(c.y) - rad, width: rad * 2, height: rad * 2)),
                     with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.96, blue: 0.85).opacity(0.38 * swell), Color(red: 1, green: 0.9, blue: 0.7).opacity(0.12 * swell), .clear]),
                                           center: c, startRadius: 0, endRadius: rad))
        }
        // then the stillness: the scene darkens softly toward the card
        let climax = r.level.mode == .tree ? 4.8 : 3.2
        let settle = smooth((e - climax) / Journey.settleLen)
        if settle > 0.005 {
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.02, green: 0.02, blue: 0.06).opacity(0.55 * settle)))
        }
    }

    /// What sits in front: the thing you look at, its ring, and a short caption.
    func drawFront(_ ctx: inout GraphicsContext, size: CGSize, engine: Engine, mode: PlayMode, run: LevelRun?) {
        guard engine.running && !engine.calibrating else { Scene3D.shared.off(); return }
        // the 3D layer shows only what this frame hands it
        if mode != .heart { Scene3D.shared.setHeart(Heart3DState()) }
        if mode != .balloon { Scene3D.shared.setBalloon(Balloon3DState()); Scene3D.shared.setLead(Balloon3DState()) }
        let live = engine.live
        let h = max(1, Double(size.height)), m = Double(min(size.width, size.height))
        switch mode {
        case .balloon:
            let R = m * 0.11
            // the whole balloon: the top of its focus ring down to the basket
            targetY = (by + 0.2 * R) / h; reach = 1.75 * R / h
        case .heart:
            targetY = cy; reach = 0.27 * m / h
        case .tunnel:
            targetY = cy; reach = ([.rise, .climb, .call].contains(run?.level.game ?? .plain) ? 0.065 : 0.1) * m / h
        case .tree:
            targetY = cy; reach = 0.08 * m / h
        }
        switch mode {
        case .balloon: balloonFront(&ctx, size: size, live: live, run: run)
        case .heart: heart(&ctx, size: size, live: live, run: run)
        case .tunnel: tunnelFront(&ctx, size: size, live: live, run: run)
        case .tree: treeFront(&ctx, size: size, live: live, run: run)
        }
        drawSparks(&ctx)
        finishGlow(&ctx, size: size, run: run)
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

    private func caption(_ ctx: inout GraphicsContext, size: CGSize, _ s: String, at fixedY: Double? = nil) {
        guard !s.isEmpty else { return }
        var g = ctx
        g.opacity = 0.85
        if let fy = fixedY {
            g.draw(Text(s).font(.footnote.weight(.medium)).foregroundColor(Palette.foam), at: CGPoint(x: size.width / 2, y: size.height * fy))
            return
        }
        // above the target, unless the target is up there too; then just below it
        var y = 0.2
        if abs(targetY - y) < reach + 0.05 { y = targetY + reach + 0.055 }
        if let z = statueZone, y > Double(z.minY) - 0.03 { y = max(0.12, min(0.2, targetY - reach - 0.055)) }
        g.draw(Text(s).font(.footnote.weight(.medium)).foregroundColor(Palette.foam),
               at: CGPoint(x: size.width / 2, y: size.height * y))
    }

    private func levelCaption(_ run: LevelRun?, fallback: String) -> String {
        guard let r = run else { return fallback }
        if r.won { return r.level.finish }
        if r.level.hidden { return r.level.name }
        return fallback
    }

    // MARK: tunnel

    /// The eight energy centers, from the base of the body up through the head, and the eighth
    /// above it, as fractions of the screen's height; and the color each glows.
    static let centerY: [Double] = [0.80, 0.725, 0.65, 0.57, 0.49, 0.415, 0.345, 0.15]
    static let centerRGB: [(Double, Double, Double)] = [
        (0.95, 0.25, 0.25), (1.0, 0.55, 0.20), (1.0, 0.85, 0.25), (0.35, 0.85, 0.45),
        (0.30, 0.65, 1.0), (0.38, 0.38, 0.95), (0.70, 0.45, 1.0), (1.0, 0.96, 0.85)]
    static func centerColor(_ i: Int, _ a: Double = 1) -> Color {
        let c = centerRGB[max(0, min(7, i))]
        return Color(red: c.0, green: c.1, blue: c.2).opacity(a)
    }
    /// height on screen for a fractional place on the column of centers (0 is the first, 7 the eighth)
    static func centerAt(_ e: Double) -> Double {
        let i = Int(floor(min(6.999, max(0, e))))
        return mix(centerY[i], centerY[i + 1], e - Double(i))
    }

    private func holdAt(_ engine: Engine, y: Double) {
        guard abs(y - guideY) > 0.003 else { return }
        guideY = y
        var g = Engine.Guide(); g.holdHome = true; g.holdX = 0.5; g.holdY = y
        engine.setGuide(g)
    }

    private func stepTunnel(dt: Double, F: Double, reading: Bool, mellow: Bool, engine: Engine, run: LevelRun?, field: VoidField, sz: CGSize) {
        guard let r = run else { return }
        let lv = r.level
        let w = Double(sz.width), h = Double(sz.height), m = min(w, h)
        let green = reading && F >= 0.7
        switch lv.game {
        case .soften:
            if reading && mellow { melt = min(1, melt + dt / max(10, lv.fill * 0.6)) }
        case .fade:
            let want = green ? 0.82 : (reading && F > 0.5 ? 0.55 : 0.2)
            dark += (want - dark) * min(1, dt / 6)
        case .orbs:
            stepOrbs(r, dt: dt, w: w, h: h, m: m)
        case .dive:
            stepDive(r, dt: dt)
        case .constellation:
            guard !r.won else { return }
            if !things.contains(where: { $0.kind == .star && $0.state == 0 }) && starsLit.count < 8 && readingTime > 3 {
                var x = 0.5, y = 0.4
                for _ in 0..<12 {
                    x = Double.random(in: 0.16...0.84); y = Double.random(in: 0.18...0.70)
                    let far = hypot(x - cx, (y - cy) * 1.6) > 0.25
                    let apart = starsLit.allSatisfy { hypot(x * w - Double($0.x), y * h - Double($0.y)) > 0.18 * m }
                    if far && apart { break }
                }
                things.append(Thing(kind: .star, x: x, y: y, born: t, seed: Double.random(in: 0...1)))
                dwell = 0
            }
            if let i = things.firstIndex(where: { $0.kind == .star && $0.state == 0 }) {
                let d = hypot((things[i].x - cx) * w, (things[i].y - cy) * h)
                let at = d < 0.09 * m && t - things[i].born > 0.6
                let per = max(2, lv.fill / 8 * 0.35)
                if at && reading && F >= 0.6 { dwell += dt / per } else { dwell = max(0, dwell - dt / (per * 2)) }
                if dwell >= 1 {
                    things[i].state = 1; things[i].doneAt = t
                    let p = CGPoint(x: things[i].x * w, y: things[i].y * h)
                    starsLit.append(p)
                    dwell = 0
                    Soundscape.shared.steer()
                    sparkBurst(at: p, count: 26, speed: 0.3, hearts: false)
                    if starsLit.count == 8 { field.bloom() }
                }
            }
            r.custom = (Double(starsLit.count) + dwell) / 8
        case .rise:
            let k = min(7, Int(floor(r.progress * 8 + 1e-6)))
            if k > centerLit {
                centerLit = k
                Soundscape.shared.steer()
                sparkBurst(at: CGPoint(x: 0.5 * w, y: PlayScene.centerY[k - 1] * h), count: 30, speed: 0.3, hearts: false)
            }
            if r.won && centerLit < 8 {
                centerLit = 8; field.bloom()
                sparkBurst(at: CGPoint(x: 0.5 * w, y: PlayScene.centerY[7] * h), count: 60, speed: 0.45, hearts: false)
            }
            energy = r.won ? 7 : Double(k)
            energyShown += (energy - energyShown) * min(1, dt / 1.2)
            holdAt(engine, y: PlayScene.centerAt(energyShown))
        case .climb:
            // Breath Wave: the eyes rest at the heart center while each guided breath sends one
            // wave up the whole spine. A breath held in calm focus makes the column brighter.
            holdAt(engine, y: PlayScene.centerY[3])
            guard !r.won else { energyShown += (1 - energyShown) * min(1, dt / 1.5); return }
            let idx = Int(floor(t / 10))
            if breathIdx < 0 { breathIdx = idx }
            breathSum += (reading ? meterShown : 0) * dt; breathN += dt
            if idx != breathIdx {
                let avg = breathN > 0 ? breathSum / breathN : 0
                let waves = max(6, lv.fill / 20)
                if avg >= 0.6 {
                    energy = min(1, energy + 1 / waves)
                    Soundscape.shared.steer()
                    sparkBurst(at: CGPoint(x: 0.5 * w, y: PlayScene.centerY[7] * h), count: 18, speed: 0.25, hearts: false)
                } else if avg < 0.35 {
                    energy = max(0, energy - 0.5 / waves)
                }
                breathIdx = idx; breathSum = 0; breathN = 0
            }
            energyShown += (energy - energyShown) * min(1, dt / 1.5)
            r.custom = energy
        case .call:
            guard !r.won, callIdx < 8 else { return }
            let c = PlayScene.callOrder[callIdx]
            let y = PlayScene.centerY[c]
            let at = abs(cy - y) < 0.06 && abs(cx - 0.5) < 0.16
            let per = max(5, lv.fill / 8)
            if at && reading && F >= 0.62 { callFill += dt / per } else { callFill = max(0, callFill - dt / (per * 4)) }
            if callFill >= 1 {
                callIdx += 1; callFill = 0
                Soundscape.shared.steer()
                sparkBurst(at: CGPoint(x: 0.5 * w, y: y * h), count: 30, speed: 0.3, hearts: false)
                if callIdx == 8 { field.bloom() }
            }
            r.custom = (Double(callIdx) + callFill) / 8
        default: break
        }
    }

    /// Lights coming up the tunnel to gather with your eyes.
    private func stepOrbs(_ r: LevelRun, dt: Double, w: Double, h: Double, m: Double) {
        guard !r.won else { return }
        let n = r.level.orbs
        let every = r.level.fill * 0.7 / Double(n)
        if spawnedOrbs < n && readingTime > 10 + Double(spawnedOrbs) * every {
            spawnedOrbs += 1
            var x = 0.5, y = 0.4
            for _ in 0..<8 {
                x = Double.random(in: 0.18...0.82); y = Double.random(in: 0.2...0.66)
                if hypot(x - cx, (y - cy) * 2) > 0.3 { break }
            }
            things.append(Thing(kind: .orb, x: x, y: y, born: t, seed: Double.random(in: 0...1)))
        }
        for i in things.indices where things[i].kind == .orb && things[i].state == 0 {
            let a = (t - things[i].born) / 6
            let rad = m * (0.012 + 0.07 * a * a)
            let d = hypot((things[i].x - cx) * w, (things[i].y - cy) * h)
            if a > 0.45 && d < rad * 1.7 + m * 0.04 {
                gather(i, r, w: w, h: h)
            } else if a > 1.15 {
                things[i].state = 2; things[i].doneAt = t
                r.missed += 1
            }
        }
    }

    // MARK: Deep Field, a fall into open space

    private struct Mote3D { var x: Double, y: Double, z: Double, seed: Double }
    private var dust: [Mote3D] = []
    private var clouds: [Mote3D] = []
    /// how fast you fall now, in depth units a second
    private var fall = 0.0
    /// true while Deep Field plays, so the tunnel stays far back behind the open space
    private(set) var diving = false

    private static func newMote(far: Double, near: Double, spread: Double) -> Mote3D {
        // never straight down the middle, so nothing flies through the light you look at
        let a = Double.random(in: 0..<(2 * Double.pi)), rr = spread * sqrt(Double.random(in: 0.02...1))
        return Mote3D(x: cos(a) * rr, y: sin(a) * rr, z: Double.random(in: near...far), seed: Double.random(in: 0...1))
    }

    /// Calm focus carries you down; when it slips you drift. Nothing to catch and nothing to steer.
    private func stepDive(_ r: LevelRun, dt: Double) {
        if dust.isEmpty {
            dust = (0..<(reduceMotion ? 160 : 320)).map { _ in PlayScene.newMote(far: 1, near: 0.05, spread: 1.2) }
            clouds = (0..<6).map { _ in PlayScene.newMote(far: 1.8, near: 0.4, spread: 0.9) }
        }
        // after the finish the fall slows to a stop with the settle; the cap keeps stars passing gently
        let want = r.won ? 0 : 0.04 + 0.42 * meterShown * (0.6 + 0.4 * r.progress)
        fall += (want * (reduceMotion ? 0.35 : 1) - fall) * min(1, dt / (r.won ? 2.5 : 0.8))
        for i in dust.indices {
            dust[i].z -= fall * dt
            if dust[i].z < 0.04 { dust[i] = PlayScene.newMote(far: 1, near: 0.95, spread: 1.2) }
        }
        for i in clouds.indices {
            clouds[i].z -= fall * 0.35 * dt
            if clouds[i].z < 0.3 { clouds[i] = PlayScene.newMote(far: 1.8, near: 1.7, spread: 0.9) }
        }
    }

    private func diveBack(_ ctx: inout GraphicsContext, size: CGSize, run: LevelRun?) {
        guard let r = run else { return }
        let w = Double(size.width), h = Double(size.height), m = min(w, h)
        let c = CGPoint(x: cx * w, y: cy * h)
        let vivid = 0.45 + 0.55 * meterShown
        // deep space: the far tunnel shows only as a faint colour behind it
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.0, green: 0.0, blue: 0.02).opacity(0.55)))
        // clouds of light, far and slow
        let hues = [0.74, 0.52, 0.92, 0.62, 0.08, 0.80]
        for (k, cloud) in clouds.enumerated() {
            let p = CGPoint(x: Double(c.x) + cloud.x / cloud.z * m * 0.55, y: Double(c.y) + cloud.y / cloud.z * m * 0.55)
            let rad = min(m * 1.4, m * 0.32 / cloud.z)
            let fade = smooth((1.8 - cloud.z) / 0.5) * smooth((cloud.z - 0.3) / 0.4)
            let col = Color(hue: hues[k % hues.count], saturation: 0.6, brightness: 0.9)
            ctx.fill(Path(ellipseIn: CGRect(x: Double(p.x) - rad, y: Double(p.y) - rad, width: rad * 2, height: rad * 2)),
                     with: .radialGradient(Gradient(colors: [col.opacity(0.24 * fade * vivid), col.opacity(0.07 * fade * vivid), .clear]),
                                           center: p, startRadius: 0, endRadius: rad))
        }
        // the light far below: it grows as you go deeper
        let lr = m * (0.03 + 0.09 * smooth(r.progress))
        ctx.fill(Path(ellipseIn: CGRect(x: Double(c.x) - lr * 3, y: Double(c.y) - lr * 3, width: lr * 6, height: lr * 6)),
                 with: .radialGradient(Gradient(colors: [Color.white.opacity(0.55 * vivid), Color(red: 0.75, green: 0.85, blue: 1).opacity(0.22 * vivid), .clear]),
                                       center: c, startRadius: 0, endRadius: lr * 3))
        // stars passing as you fall, each with a short trail along its path
        for d in dust {
            let k = m * 0.5
            let p = CGPoint(x: Double(c.x) + d.x / d.z * k, y: Double(c.y) + d.y / d.z * k)
            guard p.x > -20 && p.x < size.width + 20 && p.y > -20 && p.y < size.height + 20 else { continue }
            let z0 = d.z + min(0.08, fall * 0.07)
            let q = CGPoint(x: Double(c.x) + d.x / z0 * k, y: Double(c.y) + d.y / z0 * k)
            let near = 1 - d.z
            let a = smooth(near / 0.35) * (0.35 + 0.65 * vivid)
            let rad = min(2.4, 0.5 + 0.1 / d.z)
            let col = Color(hue: 0.55 + 0.15 * d.seed, saturation: 0.15 + 0.2 * d.seed, brightness: 1)
            var trail = Path(); trail.move(to: q); trail.addLine(to: p)
            ctx.stroke(trail, with: .color(col.opacity(0.6 * a)), lineWidth: rad)
            ctx.fill(Path(ellipseIn: CGRect(x: Double(p.x) - rad, y: Double(p.y) - rad, width: rad * 2, height: rad * 2)), with: .color(col.opacity(a)))
        }
    }

    private func gather(_ i: Int, _ r: LevelRun, w: Double, h: Double) {
        things[i].state = 1; things[i].doneAt = t
        r.collected += 1
        Soundscape.shared.steer()
        sparkBurst(at: CGPoint(x: things[i].x * w, y: things[i].y * h), count: 24, speed: 0.3, hearts: false)
    }

    private func tunnelFront(_ ctx: inout GraphicsContext, size: CGSize, live: Live, run: LevelRun?) {
        let w = Double(size.width), h = Double(size.height), m = min(w, h)
        let game = run?.level.game ?? .plain
        // Quiet Mind: the light dims toward a single point as the mind quiets
        if game == .fade && dark > 0.01 {
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .radialGradient(Gradient(colors: [Color.black.opacity(dark * 0.55), Color.black.opacity(dark)]),
                                           center: CGPoint(x: cx * w, y: cy * h), startRadius: m * 0.04, endRadius: m * 0.5))
        }
        if [.rise, .climb, .call].contains(game) { centers(&ctx, w: w, h: h, m: m, run: run) }
        if game == .constellation { constellation(&ctx, w: w, h: h, m: m) }
        // lights coming up the tunnel
        for o in things where o.kind == .orb {
            let p = CGPoint(x: o.x * w, y: o.y * h)
            let hue = Color(hue: frac(0.12 + o.seed * 0.5), saturation: 0.55, brightness: 1)
            let a = (t - o.born) / 6
            let fade = o.state == 0 ? smooth(a / 0.2) * (a > 1 ? max(0, 1 - (a - 1) / 0.15) : 1) : max(0, 1 - (t - o.doneAt) / 0.5)
            guard fade > 0.01 else { continue }
            let rad = m * (0.012 + 0.07 * min(1.1, a) * min(1.1, a)) * (o.state == 1 ? 1 + 2 * (t - o.doneAt) : 1)
            ctx.fill(Path(ellipseIn: CGRect(x: o.x * w - rad * 2.2, y: o.y * h - rad * 2.2, width: rad * 4.4, height: rad * 4.4)),
                     with: .radialGradient(Gradient(colors: [Color.white.opacity(0.9 * fade), hue.opacity(0.55 * fade), hue.opacity(0)]),
                                           center: p, startRadius: 0, endRadius: rad * 2.2))
        }
        if live.mode == .reading || run != nil {
            let c = CGPoint(x: cx * w, y: cy * h)
            let hidden = run.map { $0.level.hidden && !$0.won } ?? false
            let small = [.rise, .climb, .call].contains(game)
            var g = ctx
            if game == .fade { g.opacity = max(0.08, 1 - dark * 1.1) }
            FocusColor.ring(&g, at: c, radius: m * (small ? 0.065 : 0.1), F: run?.won == true ? 1 : live.F, fill: meterShown, progress: run == nil || hidden ? nil : fillShown)
            if game == .soften { frost(&ctx, at: c, radius: m * 0.1) }
            if live.steering || game == .fade {
                let d = 7.0
                ctx.fill(Path(ellipseIn: CGRect(x: Double(c.x) - d / 2, y: Double(c.y) - d / 2, width: d, height: d)),
                         with: .color(game == .fade ? Color.white.opacity(0.9) : FocusColor.color(live.F, opacity: 0.95)))
            }
        }
        guard let r = run else { return }
        var s = ""
        switch game {
        case .orbs: s = "Lights \(r.collected) of \(r.level.orbs)"
        case .returns: if r.returns > 0 { s = r.returns == 1 ? "1 return" : "\(r.returns) returns" }
        case .soften: s = melt < 0.98 ? "Soften your face to melt the frost" : "The frost is gone"
        case .constellation: s = starsLit.count < 8 ? "Star \(starsLit.count + 1) of 8 · look at it and hold calm" : "The constellation is complete"
        case .rise:
            let n = min(8, centerLit + 1)
            s = r.won ? "All eight centers are full" : (sin(t / 10 * 2 * Double.pi) > 0 ? "Breathe in · up to center \(n)" : "Breathe out · it settles at center \(n)")
        case .climb: s = r.won ? "The whole column is lit" : (sin(t / 10 * 2 * Double.pi) > 0 ? "Breathe in · the wave rises" : "Breathe out · let it settle")
        case .call: s = callIdx < 8 ? "Center \(PlayScene.callOrder[callIdx] + 1) wavers · rest on it and breathe · \(callIdx) of 8 steady" : "All eight in balance"
        case .fade: s = ""
        default: break
        }
        caption(&ctx, size: size, levelCaption(r, fallback: s))
    }

    /// Soft Gaze: thin crystals of frost round the ring, which melt away as your face softens.
    private func frost(_ ctx: inout GraphicsContext, at c: CGPoint, radius R: Double) {
        for k in 0..<16 {
            let gone = smooth((melt - Double(k) / 16 * 0.9) / 0.12)
            guard gone < 0.99 else { continue }
            let a = Double(k) / 16 * 2 * Double.pi + 0.1 * sin(Double(k) * 3.7)
            let len = R * (0.35 + 0.25 * frac(Double(k) * 0.618))
            let p0 = CGPoint(x: Double(c.x) + cos(a) * R * 1.08, y: Double(c.y) + sin(a) * R * 1.08)
            let p1 = CGPoint(x: Double(p0.x) + cos(a) * len, y: Double(p0.y) + sin(a) * len)
            var sh = Path()
            sh.move(to: p0); sh.addLine(to: p1)
            let side = a + 0.6
            sh.move(to: CGPoint(x: Double(p0.x) + cos(a) * len * 0.5, y: Double(p0.y) + sin(a) * len * 0.5))
            sh.addLine(to: CGPoint(x: Double(p0.x) + cos(a) * len * 0.5 + cos(side) * len * 0.3,
                                   y: Double(p0.y) + sin(a) * len * 0.5 + sin(side) * len * 0.3))
            ctx.stroke(sh, with: .color(Color(red: 0.82, green: 0.94, blue: 1).opacity(0.7 * (1 - gone))), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
        }
    }

    /// Constellation: the stars lit so far, joined in the order you lit them, and the one waiting.
    private func constellation(_ ctx: inout GraphicsContext, w: Double, h: Double, m: Double) {
        if starsLit.count > 1 {
            var line = Path()
            line.move(to: starsLit[0])
            for p in starsLit.dropFirst() { line.addLine(to: p) }
            ctx.stroke(line, with: .color(Color(red: 0.85, green: 0.9, blue: 1).opacity(0.45)), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
        }
        for p in starsLit { star(&ctx, at: p, r: m * 0.018, a: 1) }
        if let o = things.first(where: { $0.kind == .star && $0.state == 0 }) {
            let p = CGPoint(x: o.x * w, y: o.y * h)
            let appear = smooth((t - o.born) / 0.8)
            star(&ctx, at: p, r: m * (0.012 + 0.01 * dwell), a: appear * (0.55 + 0.25 * sin(t * 2)))
            if dwell > 0.01 {
                var arc = Path()
                arc.addArc(center: p, radius: m * 0.045, startAngle: .radians(-Double.pi / 2), endAngle: .radians(-Double.pi / 2 + dwell * 2 * Double.pi), clockwise: false)
                ctx.stroke(arc, with: .color(FocusColor.color(1, opacity: 0.85)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            }
        }
    }

    private func star(_ ctx: inout GraphicsContext, at p: CGPoint, r: Double, a: Double) {
        ctx.fill(Path(ellipseIn: CGRect(x: Double(p.x) - r * 3, y: Double(p.y) - r * 3, width: r * 6, height: r * 6)),
                 with: .radialGradient(Gradient(colors: [Color.white.opacity(0.9 * a), Color(red: 0.6, green: 0.75, blue: 1).opacity(0.35 * a), .clear]),
                                       center: p, startRadius: 0, endRadius: r * 3))
        var glint = Path()
        glint.move(to: CGPoint(x: Double(p.x) - r * 2.6, y: Double(p.y))); glint.addLine(to: CGPoint(x: Double(p.x) + r * 2.6, y: Double(p.y)))
        glint.move(to: CGPoint(x: Double(p.x), y: Double(p.y) - r * 2.6)); glint.addLine(to: CGPoint(x: Double(p.x), y: Double(p.y) + r * 2.6))
        ctx.stroke(glint, with: .color(Color.white.opacity(0.5 * a)), lineWidth: 1)
    }

    /// The eight energy centers as a column of light: a soft line up through the body, the head,
    /// and the eighth center floating above it. Lit centers glow in their colors.
    private func centers(_ ctx: inout GraphicsContext, w: Double, h: Double, m: Double, run: LevelRun?) {
        guard let r = run else { return }
        let x = 0.5 * w
        let ys = PlayScene.centerY.map { $0 * h }
        // the body's line, the head, and a fine thread up to the eighth
        var spine = Path()
        spine.move(to: CGPoint(x: x, y: ys[0] + 0.03 * h)); spine.addLine(to: CGPoint(x: x, y: ys[6]))
        ctx.stroke(spine, with: .linearGradient(Gradient(colors: [Color.white.opacity(0.10), Color.white.opacity(0.22)]),
                                                startPoint: CGPoint(x: x, y: ys[0]), endPoint: CGPoint(x: x, y: ys[6])), lineWidth: 2)
        let headR = 0.075 * h
        ctx.stroke(Path(ellipseIn: CGRect(x: x - headR * 0.78, y: (ys[5] + ys[6]) / 2 - headR, width: headR * 1.56, height: headR * 2)),
                   with: .color(Color.white.opacity(0.12)), lineWidth: 1.5)
        var thread = Path()
        thread.move(to: CGPoint(x: x, y: ys[6] - headR * 0.9)); thread.addLine(to: CGPoint(x: x, y: ys[7] + 0.03 * h))
        ctx.stroke(thread, with: .color(Color.white.opacity(0.16)), style: StrokeStyle(lineWidth: 1, dash: [3, 6]))

        // how lit each center is, 0 to 1, for this game
        var lit = [Double](repeating: 0, count: 8)
        var calling = -1
        switch r.level.game {
        case .rise:
            let p = r.won ? 8 : r.progress * 8
            for i in 0..<8 { lit[i] = cl(p - Double(i)) }
        case .climb:
            // all eight glow faintly together; each in-breath sends a wave up through them
            let rising = sin(t / 10 * 2 * Double.pi) > 0
            let front = breath * 7
            for i in 0..<8 {
                let wave = (0.3 + 0.5 * meterShown) * exp(-pow(Double(i) - front, 2) / 1.2) * (rising ? 1 : 0.45)
                lit[i] = cl(0.12 + 0.75 * energyShown + wave)
            }
            if r.won { lit = [Double](repeating: 1, count: 8) }
        case .call:
            // out of balance: each center not yet steadied wavers slowly, at its own pace
            for i in 0..<8 { lit[i] = 0.12 + 0.28 * (0.5 + 0.5 * sin(t * (0.45 + 0.07 * Double(i)) + Double(i) * 1.7)) }
            for k in 0..<min(callIdx, 8) { lit[PlayScene.callOrder[k]] = 1 }
            if callIdx < 8 { calling = PlayScene.callOrder[callIdx]; lit[calling] = max(lit[calling], callFill) }
        default: break
        }
        for i in 0..<8 {
            let p = CGPoint(x: x, y: ys[i])
            let base = m * (i == 7 ? 0.03 : 0.024)
            let l = lit[i]
            let breathe = 1 + 0.06 * sin(t * 1.2 + Double(i))
            if l > 0.01 {
                ctx.fill(Path(ellipseIn: CGRect(x: x - base * 4, y: Double(p.y) - base * 4, width: base * 8, height: base * 8)),
                         with: .radialGradient(Gradient(colors: [PlayScene.centerColor(i, 0.55 * l), PlayScene.centerColor(i, 0)]),
                                               center: p, startRadius: 0, endRadius: base * 4 * breathe))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: x - base, y: Double(p.y) - base, width: base * 2, height: base * 2)),
                     with: .radialGradient(Gradient(colors: [Color.white.opacity(0.25 + 0.7 * l), PlayScene.centerColor(i, 0.35 + 0.6 * l)]),
                                           center: p, startRadius: 0, endRadius: base))
            if i == calling {
                let pulse = 0.5 + 0.5 * sin(t * 2.4)
                ctx.stroke(Path(ellipseIn: CGRect(x: x - base * 2.2, y: Double(p.y) - base * 2.2, width: base * 4.4, height: base * 4.4)),
                           with: .color(PlayScene.centerColor(i, 0.4 + 0.5 * pulse)), lineWidth: 2)
            }
        }
        // Rising, led by breath: on each in-breath a light rises from the base to the center
        // you're filling, and on the out-breath it settles there (a ten-second breath, paced by
        // the light, never measured)
        if r.level.game == .rise && !r.won {
            let k = min(7, centerLit)
            let rising = sin(t / 10 * 2 * Double.pi) > 0
            let yb = mix(ys[0], ys[k], breath)
            let a = (0.25 + 0.6 * meterShown) * (rising ? 1 : 0.4 + 0.6 * breath)
            ctx.fill(Path(CGRect(x: x - 2.5, y: yb, width: 5, height: max(0, ys[0] - yb))),
                     with: .linearGradient(Gradient(colors: [PlayScene.centerColor(k, 0.4 * a), Color.white.opacity(0.03)]),
                                           startPoint: CGPoint(x: x, y: yb), endPoint: CGPoint(x: x, y: ys[0])))
            let br = m * 0.03
            ctx.fill(Path(ellipseIn: CGRect(x: x - br * 2, y: yb - br * 2, width: br * 4, height: br * 4)),
                     with: .radialGradient(Gradient(colors: [Color.white.opacity(0.85 * a), PlayScene.centerColor(k, 0.5 * a), .clear]),
                                           center: CGPoint(x: x, y: yb), startRadius: 0, endRadius: br * 2))
        }
        // Breath Wave and Balance: the column of light from base to crown, brighter as it fills;
        // Balance's column appears once all eight are steady
        let column = r.level.game == .climb ? energyShown : (r.level.game == .call && (r.won || callIdx >= 8) ? 1 : 0)
        if column > 0.01 {
            ctx.fill(Path(CGRect(x: x - 3, y: ys[7], width: 6, height: max(0, ys[0] - ys[7]))),
                     with: .linearGradient(Gradient(colors: [Color.white.opacity(0.10 + 0.45 * column), Color(red: 1, green: 0.85, blue: 0.6).opacity(0.08 + 0.3 * column)]),
                                           startPoint: CGPoint(x: x, y: ys[7]), endPoint: CGPoint(x: x, y: ys[0])))
        }
    }

    // MARK: balloon

    /// where the balloon's centre sits on the grass before it lifts, and where it lifts off
    static let groundY = 0.70, liftOffY = 0.45
    /// the balloon's centre before lift-off, so its basket rests on that place's ground
    static func groundY(_ place: Place?) -> Double { groundY + ((place ?? .bigSur).groundLine - Place.ground) }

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
            let hy = mix(PlayScene.groundY(run?.level.place), PlayScene.liftOffY, smooth(liftShown))
            if abs(hy - holdYSent) > 0.002 {
                holdYSent = hy
                var g = Engine.Guide(); g.holdHome = true; g.holdX = 0.5; g.holdY = hy
                engine.setGuide(g)
            }
            if lift >= 1 && liftShown > 0.97 {
                aloft = true; liftedAt = t
                carryAlt = 0.4
                holdXSent = -1; holdYSent = -1
                Soundscape.shared.cleared()
                field.bloom()
            }
            speed += (0 - speed) * min(1, dt / 1.2)
        } else {
            let want = reading ? cl((F - 0.45) / 0.4) + 0.4 * surge : 0
            speed += (want - speed) * min(1, dt / 0.9)
            // Carried: nothing to steer. Calm focus lifts the balloon and carries it along the
            // place; when focus slips it sinks gently. Your eyes rest on the burner, which the
            // centre holds on, so the balloon and the ring move as one.
            carryAlt += ((reading ? cl((F - 0.45) / 0.4) : 0) - carryAlt) * min(1, dt / 2.5)
            let hx = 0.36 + 0.2 * smooth(run?.progress ?? 0)
            let hy = mix(0.56, 0.30, carryAlt)
            if abs(hx - holdXSent) > 0.002 || abs(hy - holdYSent) > 0.002 {
                holdXSent = hx; holdYSent = hy
                var g = Engine.Guide(); g.holdHome = true; g.holdX = hx; g.holdY = hy; g.wander = 0
                engine.setGuide(g)
            }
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
        // Sea Breeze and Horizon: a breeze that rises and turns, pushing the balloon off course;
        // tension makes it gust harder
        if aloft && (run?.level.wind ?? false) {
            let want = sin(aloftTime * 0.21) * (0.6 + 0.4 * sin(aloftTime * 0.09 + 1))
            breeze += (want - breeze) * min(1, dt / 2)
            // only tension stirs it: soft and still, the air goes calm
            let force = breeze * (0.15 + 1.0 * gust)
            pushX += force * 0.25 * w * dt
            pushY += force * 0.06 * h * dt * sin(aloftTime * 0.5)
        }
        let popped = t - popAt < 2.5
        run?.paused = popped
        bx = cx * w + pushX
        by = cy * h + pushY - statueLift

        guard let r = run, aloft, !r.won else { return }
        let lv = r.level
        // Golden Hour: the lead balloon flies its own slow course; stay beside it
        if lv.game == .follow {
            // it flies just ahead at your height; calm closes the gap, a slip lets it pull away
            leadX = min(0.86, cx + 0.32 - 0.20 * meterShown)
            leadY = cy - 0.03 + 0.03 * sin(aloftTime * 0.23 + 0.7)
            // the lead balloon flies over a sacred landmark too, never in front of it
            let leadTop = statueZone.map { Double($0.minY) - 2.0 * R / h - 0.01 } ?? 1
            leadDrop += (max(0, leadY - leadTop) - leadDrop) * min(1, dt / 0.6)
            leadY -= leadDrop
            near = hypot(leadX * w - bx, leadY * h - by) < 2.4 * R && meterShown > 0.55
            if near && reading { r.followSeconds += dt }
        }
        // lanterns and gates float in from ahead, spaced over the flight
        // while a sacred landmark is near or on screen, everything stays above it
        let ceilY = statueZone.map { Double($0.minY) - 0.06 }
        // which way things come: from the right (dir 1), or from the left where the scenery flows right
        let dir: Double = (lv.place?.flowsRight ?? false) ? -1 : 1
        func inX(_ x: Double) -> Double { dir > 0 ? x : 1 - x }
        let total = lv.lanterns + lv.gates
        if total > 0 && spawnedLanterns + spawnedGates < total && aloftTime >= nextSpawn {
            nextSpawn = aloftTime + max(6, lv.fill * 0.7 / Double(total))
            let gatesDue = lv.gates > 0 && Double(spawnedGates) / Double(lv.gates) <= Double(spawnedLanterns) / Double(max(1, lv.lanterns))
            if (gatesDue || spawnedLanterns >= lv.lanterns) && spawnedGates < lv.gates {
                spawnedGates += 1
                let top = min(0.60, max(0.30, ceilY ?? 0.60))
                things.append(Thing(kind: .gate, x: inX(1.15), y: Double.random(in: min(0.28, top - 0.02)...top), born: t, seed: Double.random(in: 0...1)))
            } else {
                spawnedLanterns += 1
                // at the height calm carries you, so a calm flight drifts through them
                let top = min(0.40, max(0.26, ceilY ?? 0.40))
                things.append(Thing(kind: .lantern, x: inX(1.1), y: Double.random(in: min(0.29, top - 0.02)...top), born: t, seed: Double.random(in: 0...1)))
            }
        }
        // obstacles, from the place: birds, kites or rock spires
        if lv.obstacles > 0 && spawnedObstacles < lv.obstacles && aloftTime >= nextObstacle {
            nextObstacle = aloftTime + max(4.5, lv.fill * 0.75 / Double(lv.obstacles))
            spawnedObstacles += 1
            let kinds = (lv.place ?? .bigSur).obstacles
            let ob = kinds[Int.random(in: 0..<kinds.count)]
            let top = min(0.60, max(0.24, ceilY ?? 0.60))
            let y = ob == .spire ? Double.random(in: 0.40...0.56) : Double.random(in: min(0.20, top - 0.02)...top)
            things.append(Thing(kind: .obstacle, x: inX(1.2), y: y, born: t, seed: Double.random(in: 0...1), ob: ob))
        }

        let drift = dt * (0.035 + 0.13 * speed)
        for i in things.indices where [.lantern, .gate, .obstacle].contains(things[i].kind) && things[i].state == 0 {
            let oldX = things[i].x
            things[i].x -= dir * (drift + (things[i].kind == .obstacle && things[i].ob == .birds ? 0.03 * dt : 0))
            if things[i].kind != .obstacle || things[i].ob != .spire {
                // wind from tension pushes them up and down, so they're harder to meet
                things[i].y = cl(things[i].y + gust * 0.05 * dt * sin(t * 0.8 + things[i].seed * 6), 0.16, 0.64)
            }
            // anything still low when the landmark comes in rises gently over it
            if let c = ceilY, things[i].y > c, things[i].ob != .spire {
                things[i].y += (c - things[i].y) * min(1, dt / 0.8)
            }
            switch things[i].kind {
            case .lantern:
                let d = hypot(things[i].x * w - bx, things[i].y * h - by)
                if d < R * 1.25 && !popped {
                    things[i].state = 1; things[i].doneAt = t; r.collected += 1; gotLanterns += 1
                    Soundscape.shared.steer()
                    sparkBurst(at: CGPoint(x: things[i].x * w, y: things[i].y * h), count: 20, speed: 0.25, hearts: false)
                } else if inX(things[i].x) < -0.1 {
                    things[i].state = 2; things[i].doneAt = t; r.missed += 1
                }
            case .gate:
                let passed = dir > 0 ? (oldX * w >= bx && things[i].x * w < bx) : (oldX * w <= bx && things[i].x * w > bx)
                if passed {
                    if abs(by / h - things[i].y) < 0.085 && !popped {
                        things[i].state = 1; r.collected += 1; gotGates += 1
                        Soundscape.shared.cleared()
                    } else {
                        things[i].state = 2; r.missed += 1
                    }
                    things[i].doneAt = t
                }
            case .obstacle:
                if inX(things[i].x) < -0.25 { things[i].state = 2; things[i].doneAt = t }
            case .orb, .star, .mote: break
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
                let topY = o.y * h + rad, botY = (run?.level.place ?? .bigSur).groundLine * h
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
        // the balloon rises over a sacred landmark, never across its face
        if let z = statueZone {
            let left = Double(z.minX) * w, right = Double(z.maxX) * w, top = Double(z.minY) * h
            let free = by + statueLift          // where it would be without the lift
            // only once it's up: on the ground it waits on its lift-off spot, even below a landmark
            let want = aloft && (bx + 1.6 * R > left && bx - 1.6 * R < right) ? max(0, free + 1.9 * R - top) : 0
            statueLift += (want - statueLift) * min(1, dt / 0.3)
        } else {
            statueLift *= exp(-dt / 0.4)
        }
        // the grass: the basket can't go below it
        let bottom = by + 1.9 * R, gy = (run?.level.place ?? .bigSur).groundLine * h + 4
        if bottom > gy { pushY -= bottom - gy; hitSomething = true }
        if hitSomething && t - lastBump > 0.8 && !lv.pops {
            lastBump = t
            Soundscape.shared.bump()
        }
        bx = cx * w + pushX
        by = cy * h + pushY - statueLift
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
        let place = run?.level.place ?? .bigSur
        place.draw(&ctx, size: size, scroll: scroll, t: t, progress: flightP)
        place.depth(&ctx, size: size, scroll: scroll, t: t)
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
            // the tail trails behind, away from where the kite is heading
            let back: Double = place.flowsRight ? -1 : 1
            var tail = Path()
            tail.move(to: CGPoint(x: x, y: y + s * 1.2))
            for j in 1...6 {
                tail.addLine(to: CGPoint(x: x + back * Double(j) * s * 0.35, y: y + s * 1.2 + Double(j) * s * 0.3 + 5 * sin(t * 3 + Double(j))))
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
        let calmGlow = run?.level.game == .night ? 0.35 + 0.65 * cl(live.mellow * 1.5) : 1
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

        // the breeze, as faint streaks drifting the way it blows
        if aloft && (run?.level.wind ?? false) && abs(breeze) > 0.05 {
            for i in 0..<10 {
                let seed = Double(i)
                let dir = breeze > 0 ? 1.0 : -1.0
                let x = frac(seed * 0.618 + t * 0.12 * dir) * w * 1.2 - 0.1 * w
                let y = (0.18 + 0.5 * frac(seed * 0.4142)) * h
                var l = Path()
                l.move(to: CGPoint(x: x, y: y)); l.addLine(to: CGPoint(x: x + dir * (20 + 30 * frac(seed * 0.9)), y: y))
                ctx.stroke(l, with: .color(Color.white.opacity(0.28 * abs(breeze))), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
            }
        }
        // the lead balloon, a little smaller, in sunset colours: a real 3D balloon like yours
        if run?.level.game == .follow && aloft {
            let a = smooth((t - liftedAt) / 1.5)
            Scene3D.shared.setLead(Balloon3DState(on: true, x: leadX * w, y: leadY * h + sin(t * 0.8 + 1) * R * 0.05, R: R * 0.8,
                                                  tilt: 0.04 * sin(t * 0.4), heat: 0.7, appear: a, light: place.balloonLight))
            if near {
                ctx.stroke(Path(ellipseIn: CGRect(x: leadX * w - R * 1.6, y: leadY * h - R * 1.4, width: R * 3.2, height: R * 3.4)),
                           with: .color(FocusColor.color(1, opacity: 0.25)), lineWidth: 1.5)
            }
        }
        // the balloon's shadow on the ground, smaller and fainter the higher it flies
        if statueZone == nil {
            let gl = place.groundLine
            let alt = cl((gl * h - (by + 1.9 * R)) / (0.5 * h))
            let sw = R * 1.9 * (1 - 0.55 * alt), shh = R * 0.32 * (1 - 0.55 * alt)
            let sy = gl * h + (gl > Place.ground ? 0.004 : 0.05) * h
            ctx.fill(Path(ellipseIn: CGRect(x: bx - sw / 2, y: sy - shh / 2, width: sw, height: shh)),
                     with: .radialGradient(Gradient(colors: [Color.black.opacity(0.30 * (1 - alt) * (place.night ? 0.4 : 1)), .clear]),
                                           center: CGPoint(x: bx, y: sy), startRadius: 0, endRadius: sw / 2))
        }

        // the balloon, unless it has just popped; a new one fades in after
        let pt = t - popAt
        let appear = pt < 2.5 ? 0 : smooth((pt - 2.5) / 0.8)
        let c = CGPoint(x: bx, y: by + (aloft || liftShown > 0.05 ? sin(t * 0.9) * R * 0.04 : 0))
        // Bayfront: a soft glow that widens and softens on a ten-second breath
        if run?.level.game == .gates && aloft && !(run?.won ?? false) {
            let br = R * (1.85 + 0.45 * breath)
            ctx.fill(Path(ellipseIn: CGRect(x: Double(c.x) - br, y: Double(c.y) - br, width: br * 2, height: br * 2)),
                     with: .radialGradient(Gradient(colors: [.clear, Color(red: 1, green: 0.85, blue: 0.7).opacity(0.10 + 0.14 * breath), .clear]),
                                           center: c, startRadius: R * 1.4, endRadius: br))
        }
        FocusColor.ring(&ctx, at: c, radius: R * 1.55, F: run?.won == true ? 1 : live.F, fill: meterShown, glow: 0.06, progress: fillShown)
        // every place's balloon is the real 3D one, lit to match the place's light
        let in3D = true
        if !(run?.level.game == .follow && aloft) { Scene3D.shared.setLead(Balloon3DState()) }
        Scene3D.shared.setBalloon(Balloon3DState(on: in3D, x: Double(c.x), y: Double(c.y), R: R,
                                                 tilt: lean + (aloft ? 0.05 * speed : 0) + gust * 0.08 * sin(t * 1.3),
                                                 heat: heat, appear: appear, light: place.balloonLight))
        if appear > 0.01 && !in3D {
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
            s = "Lift-off. Rest your eyes on the burner and let calm carry you."
        } else {
            s = String(format: "%.1f km", dist / 1000)
            if let r = run, r.level.collectibles > 0 {
                var parts: [String] = []
                if r.level.lanterns > 0 { parts.append("Lanterns \(gotLanterns) of \(r.level.lanterns)") }
                if r.level.gates > 0 { parts.append("Gates \(gotGates) of \(r.level.gates)") }
                s = parts.joined(separator: " · ")
            }
            if speed < 0.08 { s = "Drifting · " + s }
            if run?.level.game == .follow { s = near ? "Beside the lead balloon" : "Calm carries you up beside it" }
            if run?.level.game == .wind && abs(breeze) * (0.15 + gust) > 0.3 { s = "The breeze stirs · soften and it settles" }
            if run?.level.game == .gates { s = sin(t / 10 * 2 * Double.pi) > 0 ? "Breathe in" : "Breathe out" }
        }
        if t - startT < 5, let p = run?.level.place { s = p.name }
        caption(&ctx, size: size, levelCaption(run, fallback: s))
    }

    /// The balloon itself, drawn at the origin.
    private func drawBalloon(_ g: inout GraphicsContext, R: Double, lead: Bool = false) {
        // the burner's flame brightens with your focus, live, and never flickers
        let burn = lead ? 0.7 : cl(0.1 + 0.9 * heat)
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
        let body: [Color] = lead ? [Color(red: 1, green: 0.88, blue: 0.75), Color(red: 0.92, green: 0.40, blue: 0.32), Color(red: 0.45, green: 0.12, blue: 0.16)]
                                 : [Color(red: 0.85, green: 1.0, blue: 0.96), Palette.teal, Color(red: 0.06, green: 0.36, blue: 0.44)]
        g.fill(env, with: .radialGradient(Gradient(colors: body),
                                          center: CGPoint(x: -R * 0.35, y: -R * 0.45), startRadius: 0, endRadius: R * 2))
        var stripes = g
        stripes.clip(to: env)
        // gores in three colours: teal, coral and gold, like a real envelope's panels
        let widths: [Double] = [0.0, 0.45, 0.9, 1.35, 1.8, 2.25, 2.7]
        let panel: [Color] = lead ? [Color(red: 0.98, green: 0.80, blue: 0.35), Color(red: 0.55, green: 0.25, blue: 0.55), Color(red: 0.98, green: 0.80, blue: 0.35)]
                                  : [Palette.amber, Color(red: 0.95, green: 0.42, blue: 0.40), Palette.amber]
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

    // The heart center: a living heart of light, wrapped in eight petals, that grows with how
    // deep your focus is right now and shrinks when it slips. Each Heartbeat level is its own game
    // around it: grow it until it bursts (Ember), light beads with the waves it sends out (Pulse),
    // open its petals one at a time (Bloom), carry it to warm lights with your eyes (Gather), draw a
    // second flame in until they meet (Twin Flame), and breathe with it (Heart of Light).
    private var heartGame: Game = .ember

    private func stepHeart(dt: Double, F: Double, reading: Bool, hr: Double, run: LevelRun?, field: VoidField) {
        let game = run?.level.game ?? .ember
        heartGame = game
        let secs = run?.level.heartSeconds ?? 30
        let d = reading ? cl((F - 0.35) / 0.5) : 0
        depthShown += (d - depthShown) * min(1, dt / 0.35)
        beat += dt * hr / 60
        beat -= floor(beat)
        twinA += dt * (0.5 + 0.6 * charge)
        guard t >= restUntil else { size = 0; sizeShown += (0 - sizeShown) * min(1, dt / 0.25); return }
        let deep = depthShown > 0.6, slipping = depthShown < 0.42
        var full = false
        switch game {
        case .waves:
            // a wave leaves the heart every few seconds and takes 1.4 s to reach the ring
            if t >= nextWave { waves.append(t); nextWave = t + 3.2 }
            for b in waves where t - b >= 1.4 {
                if deep && beads < 8 {
                    beads += 1
                    Soundscape.shared.steer()
                    let a = -Double.pi / 2 + Double(beads - 1) / 8 * 2 * Double.pi
                    sparkBurst(at: CGPoint(x: Double(heartC.x) + cos(a) * ringR, y: Double(heartC.y) + sin(a) * ringR), count: 10, speed: 0.15, hearts: false)
                }
            }
            waves.removeAll { t - $0 >= 1.4 }
            charge = Double(beads) / 8
            full = beads >= 8
        case .petals:
            if deep { petalProg += dt / max(3, secs / 8) }
            else if slipping { petalProg = max(0, petalProg - dt / 1.2) }
            if petalProg >= 1 && petalsOpen < 8 {
                petalsOpen += 1; petalProg = 0
                Soundscape.shared.steer()
            }
            charge = (Double(petalsOpen) + petalProg) / 8
            full = petalsOpen >= 8
        case .gather:
            // Open Heart: a soft, wide gaze. Warmth spreads out from the heart while you stay deep
            // and soft, and draws back a little when focus slips
            if depthShown > 0.55 { charge += dt / secs * (0.5 + depthShown) / 1.5 }
            else if slipping { charge -= dt / (secs * 3) }
            charge = cl(charge)
            full = charge >= 1
        case .breathe:
            // a slow breath: five seconds in, five out
            if deep || depthShown > 0.55 { charge += dt / secs } else if slipping { charge -= dt / (secs * 3) }
            charge = cl(charge)
            full = charge >= 1 && breath > 0.85
        default:
            // Ember and Twin Flame: deep focus builds it, and a slip lets it fall back slowly
            if deep { charge += dt / secs * (depthShown - 0.6) / 0.4 }
            else if depthShown < 0.4 { charge -= dt / (secs * 3) }
            charge = cl(charge)
            full = charge >= 1
        }
        // its size: how deep you are right now, times how much you've built
        switch game {
        case .breathe: size = (0.45 + 0.5 * breath) * (0.55 + 0.45 * charge) * (0.5 + 0.5 * depthShown)
        // Ember: the heart takes shape from the energy drawn in, small at first and full when charged
        case .ember: size = depthShown * (0.2 + 0.8 * charge)
        default: size = depthShown * (0.55 + 0.45 * charge)
        }
        if game == .ember || game == .twin { full = full && size >= 0.985 } else { full = full && depthShown > 0.45 }
        if full && !(run?.won ?? false) {
            burstAt = t
            restUntil = t + 3
            charge = 0; beads = 0; petalsOpen = 0; petalProg = 0; motesIn = 0; waves = []; nextWave = t + 4
            run?.bursts += 1
            Soundscape.shared.cleared()
            field.bloom()
            field.reward(seconds: 6)
            burstC = heartC
            sparkBurst(at: heartC, count: 120, speed: 0.6, hearts: true)
            sizeShown = 0
            size = 0
        }
        sizeShown += (size - sizeShown) * min(1, dt / 0.25)
    }

    /// Heart of Light's breath guide, 0 (out) to 1 (in), on a ten-second cycle.
    private var breath: Double { 0.5 - 0.5 * cos((t.truncatingRemainder(dividingBy: 10)) / 10 * 2 * Double.pi) }
    private var heartSize = CGSize(width: 390, height: 844)
    private var ringR = 100.0

    // Ember: energy streaming in from beyond every edge of the screen to the heart
    private struct Inflow { var a: Double, r0: Double, u: Double, seed: Double }
    private var inflow: [Inflow] = []
    private var inflowAt = -1.0
    /// the energy that has arrived and gathered at the heart, 0 to 1
    private var gathered = 0.0

    private func stepInflow(dt: Double, w: Double, h: Double, won: Bool) {
        let far = hypot(w, h) * 0.5
        if inflow.isEmpty {
            inflow = (0..<(reduceMotion ? 110 : 240)).map { i in
                Inflow(a: Double(i) * 2.399963, r0: far * (1.08 + 0.6 * frac(Double(i) * 0.618)), u: frac(Double(i) * 0.7548), seed: frac(Double(i) * 0.37))
            }
        }
        // deeper focus draws it in faster; with focus gone it barely drifts
        let pull = (0.05 + 0.40 * depthShown) * (reduceMotion ? 0.5 : 1)
        var arrived = 0
        for i in inflow.indices {
            inflow[i].u += dt * pull * (0.7 + 0.6 * inflow[i].seed)
            if inflow[i].u >= 1 {
                arrived += 1
                if won { inflow[i].u = 1; continue }
                inflow[i].u -= 1
                inflow[i].a += 2.399963 * 3
                inflow[i].r0 = far * (1.08 + 0.6 * frac(inflow[i].r0 * 0.013 + inflow[i].seed))
            }
        }
        gathered = cl(gathered + Double(arrived) * 0.0015 - dt * 0.06 * (1 - depthShown))
    }

    private func drawInflow(_ ctx: inout GraphicsContext, c: CGPoint, m: Double) {
        let cxp = Double(c.x), cyp = Double(c.y)
        let warm = Color(red: 1, green: 0.88, blue: 0.72), rose = Color(red: 1, green: 0.55, blue: 0.62), jade = Color(red: 0.45, green: 0.95, blue: 0.70)
        let bright = 0.35 + 0.65 * meterShown
        for f in inflow where f.u < 1 {
            // a long, gentle spiral in from off screen, quickening as it nears the heart
            let k = pow(1 - f.u, 1.5)
            let rr = f.r0 * k + m * 0.02
            let ang = f.a + 1.6 * f.u
            let p = CGPoint(x: cxp + cos(ang) * rr, y: cyp + sin(ang) * rr)
            let k2 = pow(max(0, 1 - f.u + 0.035), 1.5)
            let rr2 = f.r0 * k2 + m * 0.02, ang2 = f.a + 1.6 * (f.u - 0.035)
            let q = CGPoint(x: cxp + cos(ang2) * rr2, y: cyp + sin(ang2) * rr2)
            let a = bright * smooth(f.u / 0.15) * (0.4 + 0.6 * f.u)
            let col = f.seed < 0.5 ? warm : (f.seed < 0.8 ? rose : jade)
            var trail = Path(); trail.move(to: q); trail.addLine(to: p)
            ctx.stroke(trail, with: .color(col.opacity(0.45 * a)), style: StrokeStyle(lineWidth: 1.6 + 1.4 * f.u, lineCap: .round))
            let ms = 1.2 + 2.0 * f.u
            ctx.fill(Path(ellipseIn: CGRect(x: Double(p.x) - ms, y: Double(p.y) - ms, width: ms * 2, height: ms * 2)), with: .color(col.opacity(a)))
        }
        // the gathered energy, glowing where the heart forms
        let gr = m * (0.05 + 0.12 * gathered) * (0.8 + 0.2 * meterShown)
        ctx.fill(Path(ellipseIn: CGRect(x: cxp - gr, y: cyp - gr, width: gr * 2, height: gr * 2)),
                 with: .radialGradient(Gradient(colors: [warm.opacity(0.55 * bright * (0.3 + 0.7 * gathered)), rose.opacity(0.18 * bright), .clear]),
                                       center: c, startRadius: 0, endRadius: gr))
    }

    private func heartGlow(_ ctx: inout GraphicsContext, size: CGSize, run: LevelRun?) {
        heartSize = size
        let w = Double(size.width), h = Double(size.height), m = min(w, h)
        let c = CGPoint(x: cx * w, y: cy * h)
        if heartGame == .ember {
            let dt = inflowAt < 0 ? 1.0 / 60 : min(0.1, max(0.001, t - inflowAt))
            inflowAt = t
            stepInflow(dt: dt, w: w, h: h, won: run?.won ?? false)
            drawInflow(&ctx, c: c, m: m)
        }
        // the heart's field: emerald round the outside, warm rose within
        ctx.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .radialGradient(Gradient(colors: [Color(red: 0.95, green: 0.35, blue: 0.45).opacity(0.06 + 0.22 * sizeShown),
                                                         Color(red: 0.20, green: 0.75, blue: 0.55).opacity(0.05 + 0.14 * sizeShown), .clear]),
                                       center: c, startRadius: 0, endRadius: m * (0.35 + 0.45 * sizeShown)))
        let bt = t - burstAt
        if bt >= 0 && bt < 1.4 {
            let a = bt < 0.2 ? bt / 0.2 : exp(-(bt - 0.2) / 0.35)
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.93, blue: 0.82).opacity(0.34 * a), Color(red: 0.4, green: 0.9, blue: 0.6).opacity(0.12 * a), .clear]),
                                           center: burstC, startRadius: 0, endRadius: max(w, h) * 0.8))
        }
    }

    /// A heart outline, rounder and softer than a card heart: the classic curve eased toward a circle.
    private func heartPath(center c: CGPoint, radius r: Double, soft: Double = 0.3, wobble: Double = 0) -> Path {
        var p = Path()
        let n = 120
        for i in 0...n {
            let a = Double(i) / Double(n) * 2 * Double.pi
            let hx = 16 * pow(sin(a), 3) / 16
            let hy = -(13 * cos(a) - 5 * cos(2 * a) - 2 * cos(3 * a) - cos(4 * a) + 2.5) / 16
            let ox = sin(a) * 0.95, oy = -cos(a) * 0.95 + 0.05
            let k = 1 + wobble * sin(a * 3 + t * 1.3)
            let x = mix(hx, ox, soft) * k, y = mix(hy, oy, soft) * k
            let pt = CGPoint(x: Double(c.x) + x * r, y: Double(c.y) + y * r)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }

    /// One petal, pointing along +x from the origin.
    private func petal(length L: Double, width W: Double) -> Path {
        var p = Path()
        p.move(to: .zero)
        p.addCurve(to: CGPoint(x: L, y: 0), control1: CGPoint(x: L * 0.3, y: -W), control2: CGPoint(x: L * 0.8, y: -W * 0.5))
        p.addCurve(to: .zero, control1: CGPoint(x: L * 0.8, y: W * 0.5), control2: CGPoint(x: L * 0.3, y: W))
        p.closeSubpath()
        return p
    }

    /// The living heart center at c, core radius r. `open` sets each of the eight petals, 0 to 1.
    private func drawHeartCenter(_ ctx: inout GraphicsContext, c: CGPoint, r: Double, open: [Double], pulse: Double, strain: Double, petals: Bool = true) {
        // the petals: an outer ring of eight in emerald and gold, an inner ring in rose, both turning slowly
        for layer in 0..<(petals ? 2 : 0) {
            for k in 0..<8 {
                let o = open[k]
                let a = Double(k) / 8 * 2 * Double.pi + (layer == 0 ? 0.04 : -0.06) * t + (layer == 1 ? Double.pi / 8 : 0) - Double.pi / 2
                let L = r * (layer == 0 ? 0.9 + 1.25 * o : 0.7 + 0.8 * o) * (1 + 0.03 * pulse)
                let W = r * (layer == 0 ? 0.42 : 0.34)
                var g = ctx
                g.translateBy(x: c.x, y: c.y)
                g.rotate(by: .radians(a))
                let colors: [Color] = layer == 0
                    ? [Color(red: 0.30, green: 0.85, blue: 0.60).opacity(0.10 + 0.55 * o), Color(red: 0.98, green: 0.85, blue: 0.50).opacity(0.05 + 0.5 * o)]
                    : [Color(red: 1, green: 0.55, blue: 0.62).opacity(0.10 + 0.5 * o), Color(red: 1, green: 0.85, blue: 0.75).opacity(0.05 + 0.4 * o)]
                g.fill(petal(length: L, width: W), with: .linearGradient(Gradient(colors: colors), startPoint: .zero, endPoint: CGPoint(x: L, y: 0)))
                g.stroke(petal(length: L, width: W), with: .color(Color.white.opacity(0.06 + 0.18 * o)), lineWidth: 0.8)
            }
        }
        // the heart itself: warm light at the center, deepening to crimson at its edge, and alive
        let path = heartPath(center: c, radius: r, soft: 0.3, wobble: 0.015 + 0.01 * strain)
        ctx.fill(Path(ellipseIn: CGRect(x: Double(c.x) - r * 1.9, y: Double(c.y) - r * 1.9, width: r * 3.8, height: r * 3.8)),
                 with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.45, blue: 0.5).opacity(0.3 + 0.25 * pulse), .clear]),
                                       center: c, startRadius: r * 0.4, endRadius: r * 1.9))
        ctx.fill(path, with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.95, blue: 0.82),
                                                              Color(red: 1, green: 0.55, blue: 0.55),
                                                              Color(red: 0.85, green: 0.14, blue: 0.32),
                                                              Color(red: 0.38, green: 0.03, blue: 0.14)]),
                                             center: CGPoint(x: Double(c.x), y: Double(c.y) - r * 0.1),
                                             startRadius: 0, endRadius: r * (1.15 + 0.15 * pulse)))
        // fine threads of light flowing up through it, like flame
        var inside = ctx
        inside.clip(to: path)
        for j in 0..<5 {
            let ph = t * 0.7 + Double(j) * 1.3
            let x0 = Double(c.x) + (Double(j) - 2) * r * 0.12
            var f = Path()
            f.move(to: CGPoint(x: x0, y: Double(c.y) + r * 0.95))
            f.addCurve(to: CGPoint(x: Double(c.x) + (Double(j) - 2) * r * 0.32, y: Double(c.y) - r * 0.85),
                       control1: CGPoint(x: x0 + r * 0.35 * sin(ph), y: Double(c.y) + r * 0.3),
                       control2: CGPoint(x: x0 - r * 0.35 * sin(ph * 1.3), y: Double(c.y) - r * 0.3))
            inside.stroke(f, with: .color(Color(red: 1, green: 0.92, blue: 0.75).opacity(0.18 + 0.12 * sin(ph))), lineWidth: max(1, r * 0.03))
        }
        inside.fill(Path(ellipseIn: CGRect(x: Double(c.x) - r * 0.6, y: Double(c.y) - r * 0.65, width: r * 1.2, height: r * 1.2)),
                    with: .radialGradient(Gradient(colors: [Color.white.opacity(0.55 + 0.25 * pulse), .clear]),
                                          center: CGPoint(x: Double(c.x), y: Double(c.y) - r * 0.05), startRadius: 0, endRadius: r * 0.6))
        ctx.stroke(path, with: .color(Color(red: 1, green: 0.75, blue: 0.7).opacity(0.3 + 0.4 * strain)), lineWidth: 1.2)
    }

    private func heart(_ ctx: inout GraphicsContext, size: CGSize, live: Live, run: LevelRun?) {
        let w = Double(size.width), h = Double(size.height), m = min(w, h)
        let c = CGPoint(x: cx * w, y: cy * h)
        heartC = c
        let game = heartGame
        ringR = m * 0.27
        let resting = t < restUntil
        FocusColor.ring(&ctx, at: c, radius: ringR, F: run?.won == true ? 1 : live.F, fill: meterShown, glow: 0, progress: run?.progress)

        // Pulse: the eight beads on the ring, and the waves going out to them
        if game == .waves && !resting {
            for k in 0..<8 {
                let a = -Double.pi / 2 + Double(k) / 8 * 2 * Double.pi
                let p = CGPoint(x: Double(c.x) + cos(a) * ringR, y: Double(c.y) + sin(a) * ringR)
                let on = k < beads
                let br = on ? 6.0 : 4.0
                ctx.fill(Path(ellipseIn: CGRect(x: Double(p.x) - br, y: Double(p.y) - br, width: br * 2, height: br * 2)),
                         with: .color(on ? Color(red: 1, green: 0.9, blue: 0.7) : Color.white.opacity(0.25)))
            }
            for b in waves {
                let a = (t - b) / 1.4
                let rr = mix(m * 0.08, ringR, a)
                ctx.stroke(Path(ellipseIn: CGRect(x: Double(c.x) - rr, y: Double(c.y) - rr, width: rr * 2, height: rr * 2)),
                           with: .color(Color(red: 1, green: 0.8, blue: 0.75).opacity(0.45 * (1 - a * 0.6))), lineWidth: 2)
            }
        }
        // Open Heart: warmth spreading out from the heart toward every edge of the screen
        if game == .gather {
            let far = hypot(w, h) * 0.62
            let wr = mix(m * 0.2, far, smooth(charge))
            let wa = 0.12 + 0.22 * meterShown
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.78, blue: 0.62).opacity(wa), Color(red: 1, green: 0.55, blue: 0.55).opacity(wa * 0.55), .clear]),
                                           center: c, startRadius: 0, endRadius: wr))
            // the edge of the warmth, a soft ring moving outward
            if charge < 0.995 {
                ctx.stroke(Path(ellipseIn: CGRect(x: Double(c.x) - wr * 0.8, y: Double(c.y) - wr * 0.8, width: wr * 1.6, height: wr * 1.6)),
                           with: .color(Color(red: 1, green: 0.85, blue: 0.7).opacity(0.10 * meterShown)), lineWidth: 10)
            }
        }

        let appear = resting ? 0 : smooth((t - restUntil) / 0.8)
        if appear > 0.001 {
            let s = sizeShown
            let pulse = beat < 0.1 ? beat / 0.1 : exp(-(beat - 0.1) * 6)
            let strain = s > 0.85 && charge > 0.9 ? (s - 0.85) / 0.15 : 0
            let base = m * (0.05 + 0.15 * s)
            let r = base * (1 + 0.04 * pulse + strain * 0.012 * sin(t * 40)) * appear
            // how open each petal is
            var open = [Double](repeating: 0.25 + 0.75 * s, count: 8)
            if game == .petals {
                for k in 0..<8 { open[k] = k < petalsOpen ? 1 : (k == petalsOpen ? smooth(petalProg) : 0.08) }
            }
            // Twin Flame: two flames, one cool and one warm, spiralling slowly in from opposite
            // sides as you build; you hold the center and let them come
            if game == .twin {
                let orbit = ringR * 0.92 * (1 - charge)
                let fr = m * 0.045
                for k in 0..<2 {
                    let ang = twinA + Double(k) * Double.pi
                    let p = CGPoint(x: Double(c.x) + cos(ang) * orbit, y: Double(c.y) + sin(ang) * orbit * 0.9)
                    let tint = k == 0 ? Color(red: 0.45, green: 0.85, blue: 1) : Color(red: 1, green: 0.75, blue: 0.4)
                    // a short trail along its spiral
                    var trail = Path()
                    for j in 0...10 {
                        let back = ang - Double(j) * 0.06
                        let ob = orbit + Double(j) * ringR * 0.004
                        let q = CGPoint(x: Double(c.x) + cos(back) * ob, y: Double(c.y) + sin(back) * ob * 0.9)
                        if j == 0 { trail.move(to: q) } else { trail.addLine(to: q) }
                    }
                    ctx.stroke(trail, with: .color(tint.opacity(0.35)), style: StrokeStyle(lineWidth: fr * 0.5, lineCap: .round))
                    ctx.fill(Path(ellipseIn: CGRect(x: Double(p.x) - fr * 2, y: Double(p.y) - fr * 2, width: fr * 4, height: fr * 4)),
                             with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.97, blue: 0.9).opacity(0.9), tint.opacity(0.45), .clear]),
                                                   center: p, startRadius: 0, endRadius: fr * 2))
                }
            }
            // Heart of Light: rays of light around the heart that lengthen as you breathe in and as
            // the heart fills; nine of them, a full ring at the end
            if game == .breathe {
                let rays = 9
                for k in 0..<rays {
                    let ang = Double(k) / Double(rays) * 2 * Double.pi - Double.pi / 2 + 0.03 * t
                    let len = r * (1.3 + 1.6 * charge) * (0.75 + 0.25 * breath)
                    let p0 = CGPoint(x: Double(c.x) + cos(ang) * r * 1.15, y: Double(c.y) + sin(ang) * r * 1.15)
                    let p1 = CGPoint(x: Double(c.x) + cos(ang) * (r * 1.15 + len), y: Double(c.y) + sin(ang) * (r * 1.15 + len))
                    var ray = Path(); ray.move(to: p0); ray.addLine(to: p1)
                    ctx.stroke(ray, with: .linearGradient(Gradient(colors: [Color(red: 1, green: 0.9, blue: 0.6).opacity(0.25 + 0.45 * meterShown), .clear]),
                                                          startPoint: p0, endPoint: p1), style: StrokeStyle(lineWidth: r * 0.12, lineCap: .round))
                }
            }
            if game == .ember && Scene3D.heartMesh != nil {
                // Ember's heart is the real 3D one
                Scene3D.shared.setHeart(Heart3DState(on: true, x: Double(c.x), y: Double(c.y), r: r, depth: depthShown,
                                                     open: open, pulse: pulse, appear: appear))
            } else {
                // petals belong to Bloom alone, so each Heartbeat game has its own look; Bloom shows
                // the painted lotus once its frames are in the app
                if game == .petals, LotusArt.frames > 0 {
                    LotusArt.draw(&ctx, at: c, size: r * 4.2, open: charge)
                    drawHeartCenter(&ctx, c: c, r: r * 0.45, open: open, pulse: pulse, strain: strain, petals: false)
                } else {
                    drawHeartCenter(&ctx, c: c, r: r, open: open, pulse: pulse, strain: strain, petals: game == .petals)
                }
            }
            burstR = r
        } else {
            Scene3D.shared.setHeart(Heart3DState())
        }
        if game != .ember { Scene3D.shared.setHeart(Heart3DState()) }

        guard let rn = run else { return }
        var s: String
        if t - burstAt < 2.5 {
            s = rn.bursts >= rn.level.bursts ? "Burst!" : "Burst! \(rn.bursts) of \(rn.level.bursts)"
        } else {
            let of = rn.level.bursts > 1 ? "Heart \(rn.bursts + 1) of \(rn.level.bursts) · " : ""
            switch game {
            case .waves: s = of + "Beads \(beads) of 8 · be green as each wave lands"
            case .petals: s = of + "Petals \(petalsOpen) of 8"
            case .gather: s = of + (charge < 0.03 ? "Soften your gaze to take in the whole screen" : "The warmth spreads · \(Int(charge * 100))%")
            case .twin: s = of + (charge > 0.9 ? "Nearly together" : "Draw the second flame in")
            case .breathe: s = of + (breath > 0.5 ? (sin(t / 10 * 2 * Double.pi) > 0 ? "Breathe in" : "Breathe out") : (sin(t / 10 * 2 * Double.pi) > 0 ? "Breathe in" : "Breathe out"))
            default:
                if sizeShown < 0.05 && charge < 0.02 { s = "Focus deeper to grow the heart" }
                else if charge > 0.97 { s = "Full. Go deeper still" }
                else { s = of + "\(Int(charge * 100))%" }
            }
        }
        caption(&ctx, size: size, levelCaption(rn, fallback: s))
    }

    // MARK: tree (the Grove)

    // The Grove: every game grows its tree the same way, from light. Focus first gathers light
    // down to one point on the ground; it sinks in and a seedling of that species comes up; held
    // focus grows it to a sapling and on to a full tree, its foliage arriving the way that species
    // gets it. When focus slips the growth pauses and the light dims; the tree never shrinks back.
    // Fully grown, deep focus releases it: one soft swell of light, and the tree's own leaves or
    // petals fly out past you in depth. Each game asks something of its own on the way:
    //   Seedling, a coast redwood: plain steady focus, needles from the first sprout.
    //   Still Wind, a dragon blood tree: wind rises when focus slips; it releases only once still,
    //     and its leaves spiral out on the last breath of wind.
    //   First Blossoms, a cherry: grows bare, then you look at each glowing bud until it opens.
    //   Four Seasons, a Japanese maple: spring leaves, summer red, then deep focus turns it to autumn
    //     fire; its leaves tumble free into the first snow.
    //   Deep Roots, a Moreton Bay fig: the roots spread as you stay steady and send light up; at the
    //     release the light rises from the roots before the canopy bursts.
    private let tree = FractalTree(TreeStyle())
    private var treeT0 = 0.0, treeGrowShown = 0.0, treeWind = 0.4
    /// how far the tree has come, 0 to 1 (gather, seedling, growth), and the release's charge
    private var treeG = 0.0, treeGShown = 0.0, treeCharge = 0.0, treeLight = 0.0
    private var treeBurstAt = -100.0, treeBurstDone = false
    private var buds: [Int] = [], budsOpen = 0, budDwell = 0.0
    private struct Faller { var x, y, vx, vy, rot, vr: Double; let kind: Int; let color: Int; let born: Double }
    private var fallers: [Faller] = []
    private var treeOrigin = CGPoint.zero
    private var rootPulses: [Double] = [], nextPulse = 0.0
    private var treeHoldSent = -1.0
    /// a leaf in flight after the release: x and y on the screen's plane (z = 1), z toward you
    private struct Leaf3D { var x, y, z, vx, vy, vz, rot, vr, flip, vflip: Double; let size: Double; let color: Int; let shape: Int }
    private var flyers: [Leaf3D] = []
    private var flyLast = 0.0

    // the stages, as shares of the tree's way
    private static let gatherEnd = 0.12, seedEnd = 0.20

    private func resetTree(_ lv: Level, _ g: inout Engine.Guide) {
        tree.update(TreeStyle(), species: lv.game.treeSpecies)
        // the crown stays below the text at the top of the screen
        tree.topMargin = 0.24
        treeT0 = t; treeGrowShown = 0; treeWind = tree.style.wind
        treeG = 0; treeGShown = 0; treeCharge = 0; treeLight = 0; treeBurstAt = -100; treeBurstDone = false
        budsOpen = 0; budDwell = 0; fallers = []; rootPulses = []; nextPulse = t + 2; flyers = []; treeHoldSent = -1
        // ten buds among the tips, spread across the crown
        var rng = SeededRandom(tree.style.seed &+ 99)
        var pool = tree.tips
        buds = []
        while buds.count < 10 && !pool.isEmpty {
            let k = Int(rng.next() * Double(pool.count)) % pool.count
            buds.append(pool.remove(at: k))
            pool.removeAll { abs($0 - buds.last!) < 6 }   // keep them apart
        }
        // the eyes start on the ground, where the light gathers
        g.holdHome = true; g.holdX = 0.5; g.holdY = lv.game.treeSpecies.groundY - 0.04
    }

    /// where the crown's middle sits, as a fraction of the screen's height
    static let crownY = 0.47

    private var reduceMotion: Bool { UIAccessibility.isReduceMotionEnabled }

    private func stepTree(dt: Double, F: Double, reading: Bool, tense: Bool, run: LevelRun?, field: VoidField, sz: CGSize, engine: Engine) {
        guard let r = run else { return }
        let game = r.level.game
        let full = tree.fullGrow
        // the tree's way comes from the level's fill, which only moves forward: it pauses when focus slips
        let growPart = game == .blossom ? 0.82 : 0.88
        treeG = r.won ? 1 : max(treeG, min(1, r.filled / max(1, r.level.fill * growPart)))
        treeGShown += (treeG - treeGShown) * min(1, dt / 0.7)
        // the light brightens with focus and dims when it slips
        let lightWant = reading ? cl((F - 0.35) / 0.45) : 0.1
        treeLight += (lightWant - treeLight) * min(1, dt / 0.6)
        let gp = treeGShown
        let grownT = cl((gp - PlayScene.seedEnd) / (1 - PlayScene.seedEnd - 0.12))
        let sproutT = cl((gp - PlayScene.gatherEnd) / (PlayScene.seedEnd - PlayScene.gatherEnd))
        // One continuous growth: the trunk lengthens, each fork sprouts once the limb below it has
        // grown, and twigs and leaves come last, all while the whole tree slowly gains its size.
        treeGrowShown = gp < PlayScene.gatherEnd ? 0 : full * (0.05 + 0.10 * sproutT + 0.85 * grownT)

        // wind: Still Wind blows when focus slips or you tense; elsewhere a gentle breeze
        let base = tree.style.wind
        var windWant = base * (0.6 + (tense ? 0.6 : 0))
        if game == .stillwind {
            windWant = 0.15 + 1.9 * cl((0.74 - (reading ? F : 0)) / 0.4) + (tense ? 0.4 : 0)
            if r.won { windWant = treeBurstDone ? 0.1 : 0.9 }
        }
        treeWind += (windWant - treeWind) * min(1, dt / 1.5)

        // the eyes follow the light: on the ground while it gathers, then up with the growing crown
        let foot = tree.species.groundY - 0.04
        let crownAt = mix(foot, PlayScene.crownY, smooth(grownT))
        let budsPhase = game == .blossom && treeG >= 1 && budsOpen < buds.count && !r.won
        if budsPhase {
            if treeHoldSent != -2 { treeHoldSent = -2; var g = Engine.Guide(); g.eyesLead = true; engine.setGuide(g) }
        } else if abs(crownAt - treeHoldSent) > 0.003 {
            treeHoldSent = crownAt
            var g = Engine.Guide(); g.holdHome = true; g.holdX = 0.5; g.holdY = crownAt
            engine.setGuide(g)
        }

        // First Blossoms: once grown, look at the glowing bud and hold calm until it opens
        if budsPhase {
            let b = buds[budsOpen]
            if b < tree.ends.count {
                let p = tree.ends[b]
                let w = Double(sz.width), h = Double(sz.height), m = min(w, h)
                let d = hypot(Double(p.x) - cx * w, Double(p.y) - cy * h)
                let per = max(2.5, r.level.fill / 10 * 0.3)
                if d < 0.085 * m && reading && F >= 0.6 { budDwell += dt / per } else { budDwell = max(0, budDwell - dt / (per * 2)) }
                if budDwell >= 1 {
                    budsOpen += 1; budDwell = 0
                    Soundscape.shared.steer()
                    sparkBurst(at: p, count: 16, speed: 0.18, hearts: false)
                }
            }
        }
        let budsDone = game != .blossom || budsOpen >= buds.count

        // the release: fully grown (and bloomed), deep focus charges it; it eases back slowly when focus slips.
        // A level running long asks a little less.
        let assist = cl((r.elapsed - 1.5 * r.level.minutes * 60) / (r.level.minutes * 60))
        let deep = reading && F >= 0.80 - 0.08 * assist && !tense
        let still = game != .stillwind || treeWind < 0.45
        if treeG >= 1 && budsDone && !r.won {
            if deep && still { treeCharge = min(1, treeCharge + dt / 3.5) } else { treeCharge = max(0, treeCharge - dt / 9) }
        }
        let budShare = game == .blossom ? (Double(budsOpen) + budDwell) / Double(max(1, buds.count)) : 0
        let way: Double = game == .blossom ? 0.55 * treeG + 0.35 * budShare + 0.10 * treeCharge : 0.90 * treeG + 0.10 * treeCharge
        r.custom = (r.won || treeCharge >= 1) ? 1 : min(0.999, way)

        let w = Double(sz.width)
        // things falling: Still Wind's leaves in the wind, snow after the maple's release
        var rate = 0.0, kind = 0
        if game == .stillwind && !r.won { rate = max(0, treeWind - 0.6) * 3 * cl(gp * 2 - 1) }
        if game == .seasons && r.won { rate = 9; kind = 1 }
        if rate > 0 && Double.random(in: 0...1) < rate * dt && !tree.ends.isEmpty {
            let src = tree.tips.isEmpty ? 0 : tree.tips[Int.random(in: 0..<tree.tips.count)]
            let p = kind == 1 ? CGPoint(x: Double.random(in: 0...w), y: -10) : (src < tree.ends.count ? tree.ends[src] : .zero)
            fallers.append(Faller(x: Double(p.x), y: Double(p.y), vx: Double.random(in: -10...10), vy: kind == 1 ? 40 : 20,
                                  rot: Double.random(in: 0...6), vr: Double.random(in: -2...2), kind: kind, color: Int.random(in: 0..<4), born: t))
        }
        for i in fallers.indices {
            fallers[i].vx += (treeWind * 25 * sin(t * 0.7 + Double(i)) - fallers[i].vx * 0.5) * dt
            fallers[i].x += fallers[i].vx * dt
            fallers[i].y += fallers[i].vy * dt
            fallers[i].rot += fallers[i].vr * dt
        }
        fallers.removeAll { $0.y > Double(treeOrigin.y) + 20 || t - $0.born > 20 }
        // Deep Roots: while you're steady, light runs in from the root tips and up into the crown;
        // faster as the release charges
        if game == .roots && !r.won && gp > PlayScene.seedEnd && reading && F >= 0.6 && !tense && t >= nextPulse {
            rootPulses.append(t)
            nextPulse = t + 2.6 - 1.6 * treeCharge
        }
        rootPulses.removeAll { t - $0 > 3.2 }
    }

    private var treeSeason = 1.0

    private func treeBack(_ ctx: inout GraphicsContext, size: CGSize) {
        TreeSetting.draw(&ctx, size: size, t: t, species: tree.species, season: treeSeason)
    }

    private func treeFront(_ ctx: inout GraphicsContext, size: CGSize, live: Live, run: LevelRun?) {
        let w = Double(size.width), h = Double(size.height), m = min(w, h)
        let game = run?.level.game ?? .seedling
        treeOrigin = CGPoint(x: w / 2, y: tree.species.groundY * h)
        let won = run?.won ?? false
        let gp = treeGShown
        let grownT = cl((gp - PlayScene.seedEnd) / (1 - PlayScene.seedEnd - 0.12))
        let sproutT = cl((gp - PlayScene.gatherEnd) / (PlayScene.seedEnd - PlayScene.gatherEnd))
        if won && !treeBurstDone { treeBurstDone = true; treeBurstAt = t }
        let since = t - treeBurstAt
        let after = treeBurstDone ? cl(since / 0.9) : 0       // how far the crown has emptied

        // 1. gather: light drawn down to one point on the ground
        let foot = treeOrigin
        if gp < PlayScene.seedEnd + 0.02 {
            drawGather(&ctx, foot: foot, w: w, h: h, m: m, gp: gp, sprout: sproutT)
        }

        // 2 and 3. the seedling, then the tree, growing with its own foliage
        if gp >= PlayScene.gatherEnd {
            var look = TreeLook(grow: treeGrowShown, wind: treeWind)
            // full foliage: fuller clusters than the start screen's tree, the cherry fullest in bloom
            look.fullness = game == .blossom ? 1.4 : (game == .seedling ? 1.15 : 1.3)
            // a seedling is small; it reaches full size as it grows
            look.size = 0.14 + 0.10 * sproutT + 0.76 * pow(grownT, 0.8)
            switch game {
            case .seedling:
                look.leafAmount = 1                                   // needles from the first sprout
            case .stillwind:
                look.leafAmount = cl((grownT - 0.55) / 0.40)          // the umbrella crown fills in last
            case .blossom:
                // bare while it grows, as cherries are; each bud you open adds to the bloom
                look.overlay = .blossoms
                let opened = won ? 1.0 : (Double(budsOpen) + budDwell) / Double(max(1, buds.count))
                look.leafAmount = treeG >= 1 ? 0.06 + 0.94 * opened : 0
            case .seasons:
                // spring's new leaves while it grows, summer red when grown, autumn as the release charges
                look.overlay = .leaves
                look.leafAmount = 0.25 + 0.75 * cl((grownT - 0.15) / 0.6)
                look.autumn = won ? 1 : treeCharge
            case .roots:
                look.leafAmount = cl((grownT - 0.30) / 0.55)          // the canopy spreads in the middle of its growth
                look.rootReach = 0.15 + 0.85 * grownT
            default:
                look.leafAmount = 1                                   // leaves come with each twig as it grows
            }
            // after the release the crown has given its leaves away; the redwood and fig keep some
            if treeBurstDone {
                let keep: Double
                switch game {
                case .seedling: keep = 0.45
                case .roots: keep = 0.35
                case .stillwind: keep = 0.25
                default: keep = 0
                }
                look.leafAmount *= 1 - (1 - keep) * after
                if game == .seasons { look.snow = cl((since - 1.2) / 2.5) }
            }
            // the maple's garden: summer while it grows, autumn as it charges, winter after the release
            if game == .seasons { treeSeason = treeBurstDone && since > 1.0 ? 3.5 : (treeCharge > 0.3 ? 2 : 1) } else { treeSeason = 1 }
            // the tree's own light, behind the crown, brighter with focus
            let auraR = tree.lastScale * 2.2
            let auraC = CGPoint(x: Double(foot.x), y: Double(foot.y) - tree.lastScale * 1.4)
            let auraA = (0.10 + 0.22 * treeLight) * cl(gp * 3 - 0.5) * (1 - 0.7 * after)
            ctx.fill(Path(ellipseIn: CGRect(x: Double(auraC.x) - auraR, y: Double(auraC.y) - auraR, width: auraR * 2, height: auraR * 2)),
                     with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.93, blue: 0.72).opacity(auraA), .clear]),
                                           center: auraC, startRadius: 0, endRadius: auraR))
            tree.draw(&ctx, origin: treeOrigin, bounds: size, look: look, t: t)
            // the seedling's light still sinking into the ground around its foot
            if sproutT < 1 {
                let gr = m * 0.06 * (1 - sproutT)
                ctx.fill(Path(ellipseIn: CGRect(x: Double(foot.x) - gr, y: Double(foot.y) - gr * 0.5, width: gr * 2, height: gr)),
                         with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.94, blue: 0.7).opacity(0.8 * (1 - sproutT)), .clear]),
                                               center: foot, startRadius: 0, endRadius: gr))
            }
        }

        // Deep Roots: the light running in along the roots and up into the crown; at the release,
        // one last rise from the roots before the canopy bursts
        if game == .roots {
            var pulses = rootPulses
            if treeBurstDone && since < 1.4 { pulses.append(treeBurstAt - 1.6) }
            for p0 in pulses {
                let k = (t - p0) / 3.2
                guard k >= 0 && k <= 1 else { continue }
                for re in tree.rootEnds {
                    let q: CGPoint
                    if k < 0.5 {
                        let u = k / 0.5
                        q = CGPoint(x: Double(re.x) + (Double(tree.foot.x) - Double(re.x)) * u, y: Double(re.y) + (Double(tree.foot.y) - Double(re.y)) * u)
                    } else {
                        let u = (k - 0.5) / 0.5
                        let topY = Double(tree.foot.y) - tree.lastScale * 1.3
                        q = CGPoint(x: tree.foot.x, y: Double(tree.foot.y) - (Double(tree.foot.y) - topY) * u)
                    }
                    let a = sin(Double.pi * k)
                    let gr = m * 0.03
                    ctx.fill(Path(ellipseIn: CGRect(x: Double(q.x) - gr, y: Double(q.y) - gr, width: gr * 2, height: gr * 2)),
                             with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.92, blue: 0.62).opacity(0.75 * a), .clear]),
                                                   center: q, startRadius: 0, endRadius: gr))
                }
            }
        }

        // First Blossoms: the buds, closed and glowing until you open them
        if game == .blossom && treeG >= 1 && !treeBurstDone {
            drawBuds(&ctx, m: m)
        }

        // Still Wind's leaves in the wind, and the maple's first snow
        let ownCols = tree.species.leaves(tree.style.palette, overlay: tree.style.overlay)
        for f in fallers {
            if f.kind == 1 {
                ctx.fill(Path(ellipseIn: CGRect(x: f.x - 1.6, y: f.y - 1.6, width: 3.2, height: 3.2)), with: .color(Color.white.opacity(0.85)))
            } else {
                let c = ownCols[f.color % ownCols.count]
                var g = ctx
                g.translateBy(x: f.x, y: f.y)
                g.rotate(by: .radians(f.rot))
                g.fill(Path(ellipseIn: CGRect(x: -5, y: -2.4, width: 10, height: 4.8)), with: .color(Color(red: c.0, green: c.1, blue: c.2).opacity(0.9)))
            }
        }

        // 4. the release: one soft swell of light, then the tree's own foliage flies out past you
        if treeBurstDone {
            if flyers.isEmpty && since < 0.2 {
                launchFlyers(game: game, w: w, h: h)
                // the energy that filled the tree bursts from every branch end
                let tips = tree.tips.filter { $0 < tree.ends.count }
                if !tips.isEmpty {
                    for k in stride(from: 0, to: tips.count, by: max(1, tips.count / 16)) {
                        sparkBurst(at: tree.ends[tips[k]], count: reduceMotion ? 4 : 9, speed: 0.4, hearts: false)
                    }
                }
            }
            drawRelease(&ctx, w: w, h: h, m: m, since: since, game: game)
        } else if treeCharge > 0.01 {
            // the charge: energy rising through the tree, from the trunk out to every twig, in slow
            // waves that quicken and brighten as deep focus fills it (each limb lights at most
            // about one and a half times a second)
            let gold = Color(red: 1, green: 0.88, blue: 0.55), white = Color(red: 1, green: 0.98, blue: 0.9)
            for k in 0..<2 {
                let wave = frac(t * (0.3 + 0.4 * treeCharge) + Double(k) * 0.5) * 1.3 - 0.15
                var p = Path()
                for l in tree.limbs where abs(l.depth - wave) < 0.1 {
                    p.move(to: l.s); p.addQuadCurve(to: l.e, control: l.c)
                }
                ctx.stroke(p, with: .color(gold.opacity(0.22 * treeCharge)), style: StrokeStyle(lineWidth: 7, lineCap: .round))
                ctx.stroke(p, with: .color(white.opacity(0.65 * treeCharge)), style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
            }
            // and the crown's light gathering in
            let c = CGPoint(x: Double(foot.x), y: Double(foot.y) - tree.lastScale * 1.4)
            let rr = tree.lastScale * (1.2 + 0.6 * treeCharge)
            ctx.fill(Path(ellipseIn: CGRect(x: Double(c.x) - rr, y: Double(c.y) - rr, width: rr * 2, height: rr * 2)),
                     with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.95, blue: 0.8).opacity(0.22 * treeCharge), .clear]),
                                           center: c, startRadius: 0, endRadius: rr))
        }

        // the ring: on the light as it gathers and grows, or with your eyes for First Blossoms' buds
        let c = CGPoint(x: cx * w, y: cy * h)
        let budsPhase = game == .blossom && treeG >= 1 && budsOpen < buds.count && !won
        // the energy the tree grows toward: a soft light in the crown to rest your eyes on, that
        // swells slowly and burns brighter with focus
        if gp >= PlayScene.gatherEnd && !treeBurstDone && !budsPhase {
            let swell = 0.5 + 0.5 * sin(t * 2 * Double.pi / 5)
            let er = m * (0.02 + 0.007 * swell) * (0.8 + 0.4 * meterShown)
            let ea = 0.35 + 0.6 * meterShown
            ctx.fill(Path(ellipseIn: CGRect(x: Double(c.x) - er * 3, y: Double(c.y) - er * 3, width: er * 6, height: er * 6)),
                     with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.98, blue: 0.9).opacity(ea), Color(red: 1, green: 0.85, blue: 0.5).opacity(0.35 * ea), .clear]),
                                           center: c, startRadius: 0, endRadius: er * 3))
        }
        FocusColor.ring(&ctx, at: c, radius: m * (budsPhase ? 0.05 : 0.075), F: won ? 1 : live.F, fill: meterShown, glow: 0.04, progress: fillShown)
        guard let r = run else { return }
        // above the crown, clear of everything that grows
        caption(&ctx, size: size, levelCaption(r, fallback: treeCaption(game: game, won: won)), at: 0.125)
    }

    private func treeCaption(game: Game, won: Bool) -> String {
        let name: String
        switch tree.species {
        case .redwood: name = "coast redwood"
        case .dragon: name = "dragon blood tree"
        case .cherry: name = "cherry"
        case .maple: name = "Japanese maple"
        case .fig: name = "Moreton Bay fig"
        }
        if won { return game == .seasons ? "Into the first snow" : "Released" }
        if treeGShown < PlayScene.gatherEnd { return "Focus gathers the light into the ground" }
        if treeGShown < PlayScene.seedEnd { return "A \(name) seedling" }
        if game == .blossom && treeG >= 1 && budsOpen < buds.count {
            return "Blossom \(budsOpen + 1) of \(buds.count) · look at the glowing bud"
        }
        if treeG < 1 {
            if game == .stillwind && treeWind > 0.9 { return "The wind rises when focus slips. Settle it." }
            if game == .roots { return "Stay steady and the roots spread" }
            if game == .seasons { return treeGShown < 0.6 ? "Spring" : "Summer" }
            return treeGShown < 0.55 ? "A sapling" : "Growing"
        }
        if game == .stillwind && treeWind >= 0.45 { return "Still the wind to release it" }
        if game == .seasons { return treeCharge < 0.05 ? "Deep focus turns it to autumn" : "Autumn" }
        return treeCharge < 0.05 ? "Fully grown · deep focus releases it" : "Releasing"
    }

    /// Light drifting in from all around and gathering to one point on the ground; it sinks in as the seedling comes.
    private func drawGather(_ ctx: inout GraphicsContext, foot: CGPoint, w: Double, h: Double, m: Double, gp: Double, sprout: Double) {
        let g = smooth(cl(gp / PlayScene.gatherEnd))
        let n = reduceMotion ? 40 : 90
        let bright = 0.35 + 0.65 * treeLight
        let fx = Double(foot.x), fy = Double(foot.y)
        for i in 0..<n {
            // each mote sets off at its own moment, from its own place, so they arrive one by one
            let a0 = Double(i) * 2.399963 + 2.1 * frac(Double(i) * 0.4142)
            let r0 = (0.25 + 0.75 * frac(Double(i) * 0.618 + 0.3)) * hypot(w, h) * 0.6
            let delay = 0.55 * frac(Double(i) * 0.7548)
            let gi = smooth(cl((g - delay) / (1 - delay) * 1.15))
            let swirl = a0 + 1.2 * gi + 0.15 * sin(t * 0.5 + Double(i))
            let rr = r0 * pow(1 - gi, 1.5) + m * 0.01 * (1 - gi)
            let x = fx + cos(swirl) * rr
            let y = fy + sin(swirl) * rr * 0.75 - (1 - gi) * m * 0.05
            let tw = 0.6 + 0.4 * sin(t * 1.3 + Double(i) * 1.7)
            let a = bright * tw * (0.45 + 0.55 * gi) * (1 - sprout) * (gi > 0.985 ? 0 : 1)
            let ms = m * (0.006 + 0.006 * frac(Double(i) * 0.37))
            ctx.fill(Path(ellipseIn: CGRect(x: x - ms * 2.2, y: y - ms * 2.2, width: ms * 4.4, height: ms * 4.4)),
                     with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.95, blue: 0.78).opacity(a), .clear]),
                                           center: CGPoint(x: x, y: y), startRadius: 0, endRadius: ms * 2.2))
        }
        // the gathered light on the ground, growing as more arrives, then sinking in
        let core = m * (0.02 + 0.07 * g) * (1 - 0.8 * sprout)
        let ca = bright * (0.25 + 0.75 * g) * (1 - sprout)
        ctx.fill(Path(ellipseIn: CGRect(x: fx - core * 2.5, y: fy - core * 1.4, width: core * 5, height: core * 2.8)),
                 with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.96, blue: 0.82).opacity(ca), Color(red: 1, green: 0.8, blue: 0.5).opacity(ca * 0.3), .clear]),
                                       center: foot, startRadius: 0, endRadius: core * 2.5))
    }

    private func drawBuds(_ ctx: inout GraphicsContext, m: Double) {
        let pal = tree.species.leaves(tree.style.palette, overlay: .blossoms)
        for (k, b) in buds.enumerated() where b < tree.ends.count {
            let p = tree.ends[b]
            if k < budsOpen {
                let r = m * 0.024
                let c = pal[k % pal.count]
                for p5 in 0..<5 {
                    let th = Double(p5) / 5 * 2 * Double.pi + Double(k)
                    ctx.fill(Path(ellipseIn: CGRect(x: Double(p.x) + cos(th) * r * 0.9 - r, y: Double(p.y) + sin(th) * r * 0.9 - r, width: r * 2, height: r * 2)),
                             with: .color(Color(red: c.0, green: c.1, blue: c.2).opacity(0.95)))
                }
                ctx.fill(Path(ellipseIn: CGRect(x: Double(p.x) - r * 0.4, y: Double(p.y) - r * 0.4, width: r * 0.8, height: r * 0.8)),
                         with: .color(Color(red: 1, green: 0.85, blue: 0.5)))
            } else if k == budsOpen {
                let pulse = 0.5 + 0.5 * sin(t * 2.2)
                let r = m * (0.012 + 0.008 * budDwell)
                ctx.fill(Path(ellipseIn: CGRect(x: Double(p.x) - r * 4, y: Double(p.y) - r * 4, width: r * 8, height: r * 8)),
                         with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.8, blue: 0.85).opacity(0.5 + 0.3 * pulse), .clear]),
                                               center: p, startRadius: 0, endRadius: r * 4))
                ctx.fill(Path(ellipseIn: CGRect(x: Double(p.x) - r, y: Double(p.y) - r, width: r * 2, height: r * 2)),
                         with: .color(Color(red: 1, green: 0.72, blue: 0.80)))
                if budDwell > 0.01 {
                    var arc = Path()
                    arc.addArc(center: p, radius: m * 0.045, startAngle: .radians(-Double.pi / 2), endAngle: .radians(-Double.pi / 2 + budDwell * 2 * Double.pi), clockwise: false)
                    ctx.stroke(arc, with: .color(FocusColor.color(1, opacity: 0.85)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                }
            } else {
                let r = m * 0.007
                ctx.fill(Path(ellipseIn: CGRect(x: Double(p.x) - r, y: Double(p.y) - r, width: r * 2, height: r * 2)),
                         with: .color(Color(red: 0.9, green: 0.55, blue: 0.62).opacity(0.8)))
            }
        }
    }

    /// The tree's foliage leaving it. Each leaf starts somewhere across the whole crown, on the
    /// screen's plane, and most fly out toward you in every direction, growing as they come; a few
    /// are aimed to pass close, large and soft, across the middle of the screen.
    private func launchFlyers(game: Game, w: Double, h: Double) {
        let calm = reduceMotion
        let n = calm ? 60 : (game == .blossom ? 230 : 180)
        let tips = tree.tips.filter { $0 < tree.ends.count }
        guard !tips.isEmpty else { return }
        let cols = flyColors(game).count
        let crown = flyCenter
        let shape: Int
        switch game {
        case .seedling: shape = 0        // flat redwood sprays
        case .stillwind: shape = 1       // sword-shaped dragon blood leaves
        case .blossom: shape = 2         // notched cherry petals
        case .seasons: shape = 3         // lobed maple leaves on their stems
        default: shape = 4               // broad fig leaves
        }
        let base: Double
        switch game {
        case .blossom: base = 6.5
        case .roots: base = 11
        case .seasons: base = 9
        case .stillwind: base = 13
        default: base = 12
        }
        flyers = []
        flyers.reserveCapacity(n)
        for i in 0..<n {
            let tp = tree.ends[tips[(i * 7919) % tips.count]]
            let px = Double(tp.x) + Double.random(in: -10...10), py = Double(tp.y) + Double.random(in: -10...10)
            let ox = px - Double(crown.x), oy = py - Double(crown.y)
            let d = max(1, hypot(ox, oy))
            let close = !calm && i % 16 == 0           // the few that pass right by you
            let out = (close ? Double.random(in: 5...25) : Double.random(in: 30...120)) * (calm ? 0.45 : 1)
            var vx = ox / d * out, vy = oy / d * out - Double.random(in: 0...30)
            if game == .stillwind { vx += -oy / d * 80; vy += ox / d * 80 }     // the last breath of wind turns them
            if game == .roots { vy -= 50 }                                       // carried up on the light from the roots
            let vz: Double
            if calm { vz = Double.random(in: -0.05...0.02) }
            else if close { vz = -Double.random(in: 0.55...0.75) }
            else if i % 6 == 0 { vz = Double.random(in: 0.03...0.14) }          // some drift back into the distance
            else { vz = -Double.random(in: 0.18...0.55) }
            let startX = close ? Double(crown.x) + ox * 0.25 : px, startY = close ? Double(crown.y) + oy * 0.25 : py
            flyers.append(Leaf3D(x: startX, y: startY, z: Double.random(in: 0.96...1.08), vx: vx, vy: vy, vz: vz,
                                 rot: Double.random(in: 0...6.28), vr: Double.random(in: -1.6...1.6),
                                 flip: Double.random(in: 0...6.28), vflip: Double.random(in: 1.2...3.6) * (Bool.random() ? 1 : -1),
                                 size: base * Double.random(in: 0.75...1.25), color: Int.random(in: 0..<cols), shape: shape))
        }
        flyLast = t
    }

    /// where the leaves fly out from, and where the view looks: the middle of the crown
    private var flyCenter: CGPoint { CGPoint(x: Double(treeOrigin.x), y: Double(treeOrigin.y) - tree.lastScale * 1.4) }

    private func flyColors(_ game: Game) -> [TreePalette.RGB] {
        switch game {
        case .seasons: return TreeSpecies.mapleAutumn
        case .blossom: return tree.species.leaves(tree.style.palette, overlay: .blossoms)
        default: return tree.species.leaves(tree.style.palette, overlay: .leaves)
        }
    }

    private func drawRelease(_ ctx: inout GraphicsContext, w: Double, h: Double, m: Double, since: Double, game: Game) {
        // one soft swell of light from the crown: up over 0.7 s, down over 1.6 s; never a flash
        let crown = flyCenter
        let swell = since < 0.7 ? smooth(since / 0.7) : max(0, 1 - (since - 0.7) / 1.6)
        if swell > 0.01 {
            let rr = tree.lastScale * (1.6 + 2.2 * cl(since / 1.8))
            let a = (reduceMotion ? 0.28 : 0.42) * swell
            ctx.fill(Path(ellipseIn: CGRect(x: Double(crown.x) - rr, y: Double(crown.y) - rr, width: rr * 2, height: rr * 2)),
                     with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.96, blue: 0.84).opacity(a), Color(red: 1, green: 0.85, blue: 0.6).opacity(a * 0.35), .clear]),
                                           center: crown, startRadius: 0, endRadius: rr))
        }
        // move the leaves: drag, a little gravity, tumbling
        let dt = min(0.05, max(0, t - flyLast))
        flyLast = t
        let gravity = reduceMotion ? 16.0 : 26.0
        for i in flyers.indices {
            flyers[i].vx *= 1 - 0.30 * dt
            flyers[i].vy += gravity * dt
            flyers[i].x += flyers[i].vx * dt
            flyers[i].y += flyers[i].vy * dt
            flyers[i].z += flyers[i].vz * dt
            flyers[i].rot += flyers[i].vr * dt
            flyers[i].flip += flyers[i].vflip * dt
        }
        flyers.removeAll { $0.z < 0.07 || $0.y > h * 1.6 }
        // far first, so the near ones pass in front; the view looks into the crown
        let vp = crown
        let cols = flyColors(game)
        let order = flyers.indices.sorted { flyers[$0].z > flyers[$1].z }
        let fade = cl(1 - (since - 3.5) / 1.2)
        for i in order {
            let f = flyers[i]
            let iz = 1 / f.z
            let sx = Double(vp.x) + (f.x - Double(vp.x)) * iz
            let sy = Double(vp.y) + (f.y - Double(vp.y)) * iz
            let s = f.size * iz
            guard sx > -s * 2 && sx < w + s * 2 && sy > -s * 2 && sy < h + s * 2 else { continue }
            drawFlyingLeaf(&ctx, f, at: CGPoint(x: sx, y: sy), size: s, cols: cols, fade: fade)
        }
    }

    /// One leaf in flight: its shape turns edge-on and over as it tumbles, its face lit from the
    /// upper left and its paler back showing when it turns over. Close to the camera it softens.
    private func drawFlyingLeaf(_ ctx: inout GraphicsContext, _ f: Leaf3D, at p: CGPoint, size s: Double, cols: [TreePalette.RGB], fade: Double) {
        let c = cols[f.color % cols.count]
        let turn = cos(f.flip)                          // 1 face on, 0 edge on, -1 its back to you
        let face = turn >= 0
        let open = 0.18 + 0.82 * abs(turn)
        // light: brighter as it faces up and left, the back paler and greyer
        let lit = 0.62 + 0.38 * abs(turn) * (0.6 + 0.4 * cos(f.rot + 2.3))
        var r = c.0 * lit, g = c.1 * lit, b = c.2 * lit
        if !face { r = r * 0.78 + 0.16; g = g * 0.78 + 0.16; b = b * 0.78 + 0.14 }
        let nearK = cl((0.42 - f.z) / 0.30)
        let alpha = (0.96 - 0.42 * nearK) * fade
        var gc = ctx
        gc.translateBy(x: p.x, y: p.y)
        gc.rotate(by: .radians(f.rot))
        gc.scaleBy(x: 1, y: open * (face ? 1 : -1))
        if nearK > 0.15 { gc.addFilter(.blur(radius: s * 0.05 * nearK)) }
        let shape = leafPath(f.shape, s)
        let lightC = Color(red: min(1, r * 1.18), green: min(1, g * 1.18), blue: min(1, b * 1.12))
        let darkC = Color(red: r * 0.72, green: g * 0.72, blue: b * 0.76)
        gc.fill(shape, with: .linearGradient(Gradient(colors: [lightC.opacity(alpha), darkC.opacity(alpha)]),
                                             startPoint: CGPoint(x: -s * 0.6, y: -s * 0.6), endPoint: CGPoint(x: s * 0.6, y: s * 0.6)))
        // veins, a stem, the twig of a spray
        if s > 6 {
            let vein = leafVeins(f.shape, s)
            gc.stroke(vein, with: .color(Color(red: r * 0.55, green: g * 0.55, blue: b * 0.55).opacity(0.55 * alpha)),
                      style: StrokeStyle(lineWidth: max(0.6, s * 0.035), lineCap: .round))
        }
    }

    /// Leaf outlines, each about `s` long, the base at the left and the tip at the right.
    private func leafPath(_ shape: Int, _ s: Double) -> Path {
        var p = Path()
        switch shape {
        case 0:   // a flat redwood spray: a twig with short needles in two flat rows
            p.addRoundedRect(in: CGRect(x: -s, y: -s * 0.025, width: s * 2, height: s * 0.05), cornerSize: CGSize(width: s * 0.02, height: s * 0.02))
            for k in 0..<11 {
                let x = -s * 0.85 + Double(k) * s * 0.17
                let len = s * (0.34 - 0.018 * Double(k))
                for side in [-1.0, 1.0] {
                    var n = Path()
                    n.move(to: CGPoint(x: x, y: 0))
                    n.addQuadCurve(to: CGPoint(x: x + len * 0.45, y: side * len), control: CGPoint(x: x + len * 0.05, y: side * len * 0.6))
                    n.addQuadCurve(to: CGPoint(x: x + s * 0.06, y: 0), control: CGPoint(x: x + len * 0.35, y: side * len * 0.4))
                    n.closeSubpath()
                    p.addPath(n)
                }
            }
        case 1:   // a sword: long, stiff, tapering to a point, a little curved
            p.move(to: CGPoint(x: -s * 1.5, y: 0))
            p.addQuadCurve(to: CGPoint(x: s * 1.5, y: -s * 0.10), control: CGPoint(x: 0, y: -s * 0.32))
            p.addQuadCurve(to: CGPoint(x: -s * 1.5, y: 0), control: CGPoint(x: 0, y: -s * 0.02))
            p.closeSubpath()
        case 2:   // a cherry petal, rounded, with the notch at its tip
            p.move(to: CGPoint(x: -s * 0.8, y: 0))
            p.addCurve(to: CGPoint(x: s * 0.75, y: -s * 0.18), control1: CGPoint(x: -s * 0.4, y: -s * 0.75), control2: CGPoint(x: s * 0.6, y: -s * 0.75))
            p.addLine(to: CGPoint(x: s * 0.52, y: 0))
            p.addLine(to: CGPoint(x: s * 0.75, y: s * 0.18))
            p.addCurve(to: CGPoint(x: -s * 0.8, y: 0), control1: CGPoint(x: s * 0.6, y: s * 0.75), control2: CGPoint(x: -s * 0.4, y: s * 0.75))
            p.closeSubpath()
        case 3:   // a Japanese maple leaf: five to seven slender, toothed lobes spread like a hand
            let lobes = 7
            var pts: [CGPoint] = []
            for k in 0...(lobes * 12) {
                let u = Double(k) / Double(lobes * 12)
                let a = -Double.pi * 0.95 + u * Double.pi * 1.9          // fanned open, the stem side left
                let lobe = pow(abs(cos(u * Double.pi * Double(lobes))), 2.2)
                let reach = 1.0 - 0.32 * pow(abs(u - 0.5) * 2, 2)       // the middle lobes longest
                let tooth = 0.05 * sin(u * Double.pi * Double(lobes) * 6)
                let rr = s * (0.22 + 0.78 * lobe * reach + tooth * lobe)
                pts.append(CGPoint(x: cos(a) * rr, y: sin(a) * rr))
            }
            p.move(to: .zero)
            for q in pts { p.addLine(to: q) }
            p.closeSubpath()
            p.addRoundedRect(in: CGRect(x: -s * 0.95, y: -s * 0.02, width: s * 0.95, height: s * 0.04), cornerSize: CGSize(width: s * 0.02, height: s * 0.02))
        default:  // a broad fig leaf: a wide oval with a short point and a stem
            p.move(to: CGPoint(x: -s * 0.85, y: 0))
            p.addCurve(to: CGPoint(x: s * 1.0, y: 0), control1: CGPoint(x: -s * 0.75, y: -s * 0.78), control2: CGPoint(x: s * 0.55, y: -s * 0.70))
            p.addCurve(to: CGPoint(x: -s * 0.85, y: 0), control1: CGPoint(x: s * 0.55, y: s * 0.70), control2: CGPoint(x: -s * 0.75, y: s * 0.78))
            p.closeSubpath()
            p.addRoundedRect(in: CGRect(x: -s * 1.2, y: -s * 0.025, width: s * 0.4, height: s * 0.05), cornerSize: CGSize(width: s * 0.02, height: s * 0.02))
        }
        return p
    }

    private func leafVeins(_ shape: Int, _ s: Double) -> Path {
        var v = Path()
        switch shape {
        case 1:
            v.move(to: CGPoint(x: -s * 1.4, y: -s * 0.02)); v.addQuadCurve(to: CGPoint(x: s * 1.4, y: -s * 0.09), control: CGPoint(x: 0, y: -s * 0.17))
        case 2:
            v.move(to: CGPoint(x: -s * 0.7, y: 0)); v.addLine(to: CGPoint(x: s * 0.3, y: 0))
        case 3:
            for k in 0..<7 {
                let a = -Double.pi * 0.95 + (Double(k) + 0.5) / 7 * Double.pi * 1.9
                v.move(to: .zero); v.addLine(to: CGPoint(x: cos(a) * s * 0.75, y: sin(a) * s * 0.75))
            }
        case 4:
            v.move(to: CGPoint(x: -s * 0.8, y: 0)); v.addLine(to: CGPoint(x: s * 0.9, y: 0))
            for k in 1...4 {
                let x = -s * 0.6 + Double(k) * s * 0.3
                v.move(to: CGPoint(x: x, y: 0)); v.addLine(to: CGPoint(x: x + s * 0.22, y: -s * 0.38))
                v.move(to: CGPoint(x: x, y: 0)); v.addLine(to: CGPoint(x: x + s * 0.22, y: s * 0.38))
            }
        default:
            break
        }
        return v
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
                g.fill(petal(length: s.size * 3, width: s.size * 0.9),
                       with: .color(s.size > 5 ? Color(red: 0.45, green: 0.9, blue: 0.65) : Color(red: 1, green: 0.6, blue: 0.62)))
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


/// Bloom's painted lotus: a bloom clip made into numbered frames (lotus_00, lotus_01 and on,
/// on pure black). Until they're in the app, Bloom draws its own petals.
enum LotusArt {
    static let frames: Int = {
        var n = 0
        while n < 200, UIImage(named: String(format: "lotus_%02d", n)) != nil { n += 1 }
        return n
    }()
    private static var cache: [Int: Image] = [:]
    private static func image(_ i: Int) -> Image? {
        if let im = cache[i] { return im }
        guard let ui = UIImage(named: String(format: "lotus_%02d", i)) else { return nil }
        let im = Image(uiImage: ui)
        cache[i] = im
        return im
    }
    /// Draws the lotus opened `open` of the way (0 bud, 1 fully open), blending between the two
    /// nearest frames; its black falls away because it is added as light.
    static func draw(_ ctx: inout GraphicsContext, at c: CGPoint, size: Double, open: Double) {
        guard frames > 0 else { return }
        let f = min(1, max(0, open)) * Double(frames - 1)
        let i0 = Int(floor(f)), i1 = min(frames - 1, i0 + 1), k = f - Double(i0)
        let rect = CGRect(x: Double(c.x) - size / 2, y: Double(c.y) - size / 2, width: size, height: size)
        var g = ctx
        g.blendMode = .plusLighter
        if let a = image(i0) { g.opacity = 1 - k; g.draw(a, in: rect) }
        if k > 0.01, let b = image(i1) { g.opacity = k; g.draw(b, in: rect) }
    }
}
