import SwiftUI
import UIKit

// The balloon's world: each balloon level flies over a real place, drawn in layers of light and
// colour so it reads as that place. The ground stays where it is; only the balloon moves with
// your eyes, and the land slides past slowly, the far layers slower than the near, as you fly.
//
// Fixed lines, as fractions of the screen's height: the horizon at 0.70, and the near ground
// (where the balloon starts) from 0.80 down.

fileprivate func cl(_ x: Double, _ a: Double = 0, _ b: Double = 1) -> Double { min(b, max(a, x)) }
fileprivate func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
fileprivate func frac(_ x: Double) -> Double { x - floor(x) }

/// How far a far strip has travelled, 0 to 1: it drifts with the balloon's flight, easing to a
/// stop, and it is sure to reach its end as the game nears its end, so the last things on it
/// (Mount Erciyes, Makati, Dois Irmãos) are in view for the last stretch.
fileprivate func farTravel(_ s: Double, _ p: Double) -> Double {
    let byFlight = 1 - exp(-s * 0.02)
    let x = min(1, max(0, p / 0.88))
    return max(byFlight, x * x * (3 - 2 * x))
}
fileprivate func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> Color { Color(red: r, green: g, blue: b).opacity(a) }
fileprivate func pmod(_ x: Double, _ m: Double) -> Double { let r = x.truncatingRemainder(dividingBy: m); return r < 0 ? r + m : r }

enum Obstacle { case birds, kite, spire }

enum Place: String, CaseIterable {
    case bigSur, stPete, kohSamui, rio, manila, cappadocia, tahoe

    static let horizon = 0.70
    static let ground = 0.80

    var name: String {
        switch self {
        case .bigSur: return "Big Sur, California"
        case .stPete: return "St. Petersburg, Florida"
        case .kohSamui: return "Koh Samui, Thailand"
        case .rio: return "Rio de Janeiro, Brazil"
        case .manila: return "Manila Bay, Philippines"
        case .cappadocia: return "Cappadocia, Türkiye"
        case .tahoe: return "Lake Tahoe, California"
        }
    }

    var night: Bool { self == .cappadocia && !PlaceArt.has("cappadocia_sky") }

    /// the light on the 3D balloon: 0 clear daylight, 1 the last light after sunset
    var balloonLight: Double {
        switch self {
        case .bigSur, .rio: return 0
        case .tahoe: return PlaceArt.has("tahoe_sky") ? 0 : 0.15
        case .stPete: return PlaceArt.has("stpete_far") ? 0.3 : 0.15
        case .kohSamui: return 0.45
        case .cappadocia: return 0.55
        case .manila: return 0.8
        }
    }

    /// what stands in the balloon's way here
    var obstacles: [Obstacle] {
        switch self {
        // over the painted coast, only gulls are in the way
        case .bigSur: return PlaceArt.has("bigsur_far_1") ? [.birds] : [.birds, .spire]
        case .stPete, .kohSamui, .rio, .manila: return [.birds, .kite]
        // over painted Cappadocia the fairy chimneys are the scenery, so only birds are in the way
        case .cappadocia: return PlaceArt.has("cappadocia_sky") ? [.birds] : [.spire, .birds]
        // over the lake only birds are in the way
        case .tahoe: return PlaceArt.has("tahoe_sky") ? [.birds] : [.spire, .birds]
        }
    }

    /// where the basket rests before lift-off, as a share of the screen's height: on the grass
    /// in most places, and on Tahoe City's brick path, low on the screen, over the lake
    /// The scenery here moves left to right as you fly (Big Sur, flying north along the coast,
    /// north on the left); everywhere else it moves right to left. Lanterns, gates, birds and the
    /// other balloons come in from the same side the scenery does.
    var flowsRight: Bool {
        if let bay = PaintedBay.of(self), PlaceArt.has(bay.prefix + "_sky") { return bay.flowsRight }
        return false
    }

    /// an x on screen, mirrored where the scenery flows left to right
    func flowX(_ x: Double, _ w: Double) -> Double { flowsRight ? w - x : x }

    var groundLine: Double {
        if let bay = PaintedBay.of(self), let g = bay.groundLine, PlaceArt.has(bay.prefix + "_sky") { return g }
        return Place.ground
    }

    // MARK: drawing

    /// The whole scene behind the balloon. `scroll` grows as you fly forward.
    func draw(_ ctx: inout GraphicsContext, size: CGSize, scroll: Double, t: Double, progress: Double = 0) {
        let w = Double(size.width), h = Double(size.height)
        // painted layers, where the art has been added to the app, in place of the drawn ones
        if self == .kohSamui, PlaceArt.has("samui_sky") {
            paintedSamui(&ctx, w: w, h: h, s: scroll, t: t, progress: progress)
            return
        }
        if self == .rio, PlaceArt.has("rio_sky") {
            paintedRio(&ctx, w: w, h: h, s: scroll, progress: progress)
            return
        }
        if let bay = PaintedBay.of(self), PlaceArt.has(bay.prefix + "_sky") {
            bay.draw(&ctx, w: w, h: h, s: scroll, progress: progress) { c in
                self.otherBalloons(&c, w: w, h: h, scroll: scroll, t: t)
            }
            if self == .tahoe { snowSparkle(&ctx, w: w, h: h, t: t, progress: progress, scroll: scroll) }
            return
        }
        sky(&ctx, w: w, h: h, t: t, scroll: scroll)
        switch self {
        case .bigSur: bigSur(&ctx, w: w, h: h, s: scroll, t: t)
        case .stPete: stPete(&ctx, w: w, h: h, s: scroll, t: t)
        case .kohSamui: kohSamui(&ctx, w: w, h: h, s: scroll, t: t)
        case .rio: rio(&ctx, w: w, h: h, s: scroll, t: t)
        case .manila: manila(&ctx, w: w, h: h, s: scroll, t: t)
        case .cappadocia: cappadocia(&ctx, w: w, h: h, s: scroll, t: t)
        case .tahoe: grandCanyon(&ctx, w: w, h: h, s: scroll, t: t)
        }
    }

    /// Depth and detail in front of the scene's own layers, the same for every place: soft sun
    /// rays, other balloons far off, distant birds, haze along the horizon, and a near layer that
    /// slides past faster than the land, with a soft darkening at the edges.
    func depth(_ ctx: inout GraphicsContext, size: CGSize, scroll: Double, t: Double) {
        let w = Double(size.width), h = Double(size.height), m = min(w, h)
        if let s = sun {
            // a few broad, faint rays turning very slowly
            let c = CGPoint(x: s.x * w, y: s.y * h)
            for k in 0..<5 {
                let a = Double(k) * 0.55 + 0.9 + 0.04 * sin(t * 0.05 + Double(k))
                let spread = 0.08
                var ray = Path()
                ray.move(to: c)
                ray.addLine(to: CGPoint(x: Double(c.x) + cos(a - spread) * h * 1.2, y: Double(c.y) + sin(a - spread) * h * 1.2))
                ray.addLine(to: CGPoint(x: Double(c.x) + cos(a + spread) * h * 1.2, y: Double(c.y) + sin(a + spread) * h * 1.2))
                ray.closeSubpath()
                var g = ctx
                g.clip(to: Path(CGRect(x: 0, y: 0, width: w, height: Place.horizon * h)))
                g.fill(ray, with: .radialGradient(Gradient(colors: [s.glow.opacity(0.10), s.glow.opacity(0)]),
                                                  center: c, startRadius: 0, endRadius: h * 0.9))
            }
        }
        // other balloons, far away; over a painted place they fly behind its landmark instead
        if !(PaintedBay.of(self).map { PlaceArt.has($0.prefix + "_sky") } ?? false) {
            otherBalloons(&ctx, w: w, h: h, scroll: scroll, t: t)
        }
        // distant birds, a loose line of them
        if !night {
            for i in 0..<7 {
                let seed = Double(i)
                let x = flowX(loopX(0.3 + seed * 0.035, scroll * 0.5 + t * 0.012, 0.06, 1.8, w), w)
                let y = (0.30 + 0.02 * sin(seed * 2.1)) * h + seed * 3
                let span = 4.0 + seed * 0.3
                let flap = sin(t * 4 + seed)
                var b = Path()
                b.move(to: CGPoint(x: x - span, y: y - span * 0.3 * flap))
                b.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: x - span * 0.5, y: y - span * 0.5))
                b.addQuadCurve(to: CGPoint(x: x + span, y: y - span * 0.3 * flap), control: CGPoint(x: x + span * 0.5, y: y - span * 0.5))
                ctx.stroke(b, with: .color(rgb(0.15, 0.15, 0.2, 0.45)), lineWidth: 1.1)
            }
        }
        let painted = (self == .kohSamui && PlaceArt.has("samui_sky")) || (self == .rio && PlaceArt.has("rio_sky"))
            || (PaintedBay.of(self).map { PlaceArt.has($0.prefix + "_sky") } ?? false)
        // haze where the land meets the sky
        if !painted {
            let hazeC = skyStops.last?.0 ?? .white
            ctx.fill(Path(CGRect(x: 0, y: (Place.horizon - 0.08) * h, width: w, height: 0.14 * h)),
                     with: .linearGradient(Gradient(colors: [hazeC.opacity(0), hazeC.opacity(night ? 0.10 : 0.22), hazeC.opacity(0)]),
                                           startPoint: CGPoint(x: 0, y: (Place.horizon - 0.08) * h), endPoint: CGPoint(x: 0, y: (Place.horizon + 0.06) * h)))
        }
        // the near layer: grasses and wildflowers on land, foam lines on water
        let landy = self == .bigSur || self == .cappadocia || self == .tahoe
        for i in 0..<(painted ? 0 : 26) {
            let seed = Double(i)
            let x = loopX(frac(seed * 0.618 + 0.05) * 1.4, scroll, 0.55, 1.4, w)
            let y = (0.90 + 0.09 * frac(seed * 0.4142)) * h
            if landy {
                let hh = (10 + 16 * frac(seed * 0.73)) * m / 400
                let sway = 2 * sin(t * 0.9 + seed)
                var blade = Path()
                for k in -1...1 {
                    blade.move(to: CGPoint(x: x + Double(k) * 3, y: y))
                    blade.addQuadCurve(to: CGPoint(x: x + Double(k) * 6 + sway, y: y - hh), control: CGPoint(x: x + Double(k) * 3, y: y - hh * 0.6))
                }
                let ink = night ? rgb(0.10, 0.10, 0.16) : (self == .tahoe ? rgb(0.45, 0.36, 0.20) : rgb(0.25, 0.42, 0.18))
                ctx.stroke(blade, with: .color(ink.opacity(0.9)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                if i % 4 == 0 && !night {
                    let flower = self == .tahoe ? rgb(0.98, 0.78, 0.30) : rgb(0.98, 0.62, 0.30)
                    ctx.fill(Path(ellipseIn: CGRect(x: x + sway - 2.5, y: y - hh - 2.5, width: 5, height: 5)), with: .color(flower))
                }
            } else {
                var foam = Path()
                let len = 10 + 18 * frac(seed * 0.9)
                foam.move(to: CGPoint(x: x - len, y: y)); foam.addLine(to: CGPoint(x: x + len, y: y))
                ctx.stroke(foam, with: .color(Color.white.opacity(0.18 + 0.12 * sin(t * 0.7 + seed))), lineWidth: 1.5)
            }
        }
        // a soft vignette, for depth
        ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)),
                 with: .radialGradient(Gradient(colors: [.clear, .clear, Color.black.opacity(night ? 0.35 : 0.18)]),
                                       center: CGPoint(x: w / 2, y: h * 0.45), startRadius: 0, endRadius: max(w, h) * 0.75))
    }

    private var skyStops: [(Color, Double)] {
        switch self {
        case .bigSur: return [(rgb(0.34, 0.55, 0.82), 0), (rgb(0.66, 0.79, 0.92), 0.45), (rgb(0.99, 0.86, 0.72), 0.70)]
        case .stPete: return [(rgb(0.22, 0.52, 0.88), 0), (rgb(0.55, 0.78, 0.95), 0.5), (rgb(0.92, 0.94, 0.90), 0.70)]
        case .kohSamui: return [(rgb(0.10, 0.45, 0.85), 0), (rgb(0.42, 0.74, 0.95), 0.5), (rgb(0.86, 0.95, 0.96), 0.70)]
        case .rio: return [(rgb(0.25, 0.42, 0.78), 0), (rgb(0.72, 0.68, 0.84), 0.48), (rgb(1.0, 0.78, 0.60), 0.70)]
        case .manila: return [(rgb(0.20, 0.14, 0.40), 0), (rgb(0.82, 0.38, 0.42), 0.45), (rgb(1.0, 0.72, 0.36), 0.70)]
        case .cappadocia: return [(rgb(0.02, 0.03, 0.10), 0), (rgb(0.08, 0.10, 0.28), 0.5), (rgb(0.55, 0.32, 0.45), 0.70)]
        case .tahoe: return [(rgb(0.28, 0.50, 0.80), 0), (rgb(0.70, 0.76, 0.88), 0.45), (rgb(1.0, 0.82, 0.62), 0.70)]
        }
    }

    /// where the sun sits (fractions), its size, and its colour; nil at night
    private var sun: (x: Double, y: Double, r: Double, core: Color, glow: Color)? {
        switch self {
        case .bigSur: return (0.78, 0.50, 0.045, rgb(1, 0.98, 0.9), rgb(1, 0.85, 0.6))
        case .stPete: return (0.25, 0.22, 0.04, rgb(1, 1, 0.95), rgb(1, 0.95, 0.75))
        case .kohSamui: return (0.82, 0.18, 0.04, rgb(1, 1, 0.95), rgb(1, 0.97, 0.8))
        case .rio: return (0.30, 0.48, 0.05, rgb(1, 0.95, 0.82), rgb(1, 0.70, 0.45))
        case .manila: return (0.55, 0.63, 0.085, rgb(1, 0.88, 0.55), rgb(1, 0.50, 0.25))
        case .cappadocia: return nil
        case .tahoe: return (0.20, 0.40, 0.045, rgb(1, 0.97, 0.88), rgb(1, 0.80, 0.55))
        }
    }

    private func sky(_ ctx: inout GraphicsContext, w: Double, h: Double, t: Double, scroll: Double) {
        let stops = skyStops.map { Gradient.Stop(color: $0.0, location: $0.1) }
        ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)),
                 with: .linearGradient(Gradient(stops: stops), startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
        if night {
            for i in 0..<110 {
                let sx = frac(Double(i) * 0.6180339 + 0.11) * w
                let sy = frac(Double(i) * 0.4142135 + 0.37) * h * 0.62
                let tw = 0.65 + 0.35 * sin(t * 0.6 + Double(i) * 1.7)
                let r = 0.5 + 1.3 * frac(Double(i) * 0.7548)
                ctx.fill(Path(ellipseIn: CGRect(x: sx - r, y: sy - r, width: r * 2, height: r * 2)),
                         with: .color(rgb(0.95, 0.97, 1, 0.8 * tw)))
            }
            // a thin moon
            let mx = 0.78 * w, my = 0.16 * h, mr = 0.035 * min(w, h)
            ctx.fill(Path(ellipseIn: CGRect(x: mx - mr * 3, y: my - mr * 3, width: mr * 6, height: mr * 6)),
                     with: .radialGradient(Gradient(colors: [rgb(0.9, 0.92, 1, 0.25), .clear]), center: CGPoint(x: mx, y: my), startRadius: 0, endRadius: mr * 3))
            var moon = Path(ellipseIn: CGRect(x: mx - mr, y: my - mr, width: mr * 2, height: mr * 2))
            moon.addEllipse(in: CGRect(x: mx - mr * 0.55, y: my - mr * 1.1, width: mr * 2, height: mr * 2))
            ctx.fill(moon, with: .color(rgb(0.96, 0.95, 0.88)), style: FillStyle(eoFill: true))
        }
        if let s = sun {
            let c = CGPoint(x: s.x * w, y: s.y * h)
            let r = s.r * min(w, h)
            ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)),
                     with: .radialGradient(Gradient(colors: [s.glow.opacity(0.55), s.glow.opacity(0.18), .clear]),
                                           center: c, startRadius: r, endRadius: r * 9))
            ctx.fill(Path(ellipseIn: CGRect(x: s.x * w - r, y: s.y * h - r, width: r * 2, height: r * 2)),
                     with: .radialGradient(Gradient(colors: [s.core, s.core, s.glow]), center: c, startRadius: 0, endRadius: r))
        }
        // high soft clouds drifting slowly
        for i in 0..<5 {
            let seed = Double(i)
            let x = (pmod(frac(seed * 0.381966 + 0.2) * 1.8 - scroll * 0.05 - t * 0.004, 1.8) - 0.3) * w
            let y = (0.08 + 0.34 * frac(seed * 0.5698 + 0.13)) * h
            let sc = (0.7 + 0.6 * frac(seed * 0.91)) * min(w, h) / 420
            cloud(&ctx, x: x, y: y, s: sc, alpha: night ? 0.10 : 0.55)
        }
    }

    private func cloud(_ ctx: inout GraphicsContext, x: Double, y: Double, s: Double, alpha: Double) {
        let puffs: [(Double, Double, Double)] = [(-60, 6, 30), (-28, -10, 40), (12, -18, 48), (52, -2, 36), (84, 8, 24), (8, 10, 44)]
        let lit = night ? rgb(0.7, 0.72, 0.85) : rgb(1, 1, 1)
        let shade = night ? rgb(0.3, 0.3, 0.45) : rgb(0.82, 0.84, 0.92)
        for (dx, dy, r) in puffs {
            let cx = x + dx * s, cy = y + dy * s, rr = r * s
            ctx.fill(Path(ellipseIn: CGRect(x: cx - rr, y: cy - rr, width: rr * 2, height: rr * 2)),
                     with: .radialGradient(Gradient(colors: [lit.opacity(alpha), shade.opacity(alpha * 0.7), shade.opacity(0)]),
                                           center: CGPoint(x: cx - rr * 0.25, y: cy - rr * 0.35), startRadius: 0, endRadius: rr))
        }
    }

    // a layer of land: a ridge line made of slow waves, filled down to `bottom`
    private func ridge(_ ctx: inout GraphicsContext, w: Double, h: Double, base: Double, amp: Double, seed: Double,
                       shift: Double, top: Color, bottom: Color, bottomY: Double = 1.02, shape: (Double) -> Double = { _ in 1 }) {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: bottomY * h))
        var x = 0.0
        while x <= w + 6 {
            let u = x / w + shift
            let n = 0.55 * sin(u * 4.1 + seed) + 0.3 * sin(u * 9.7 + seed * 2.3) + 0.15 * sin(u * 23.0 + seed * 0.7)
            let y = (base - amp * (0.5 + 0.5 * n) * shape(x / w)) * h
            p.addLine(to: CGPoint(x: x, y: y))
            x += 6
        }
        p.addLine(to: CGPoint(x: w, y: bottomY * h))
        p.closeSubpath()
        ctx.fill(p, with: .linearGradient(Gradient(colors: [top, bottom]),
                                          startPoint: CGPoint(x: 0, y: (base - amp) * h), endPoint: CGPoint(x: 0, y: bottomY * h)))
    }

    private func water(_ ctx: inout GraphicsContext, w: Double, h: Double, top: Color, deep: Color, t: Double, glintX: Double?) {
        let y0 = Place.horizon * h
        ctx.fill(Path(CGRect(x: 0, y: y0, width: w, height: h - y0)),
                 with: .linearGradient(Gradient(colors: [top, deep]), startPoint: CGPoint(x: 0, y: y0), endPoint: CGPoint(x: 0, y: h)))
        // a slow shimmer of light on the water, no flicker: each line fades in and out over seconds
        for i in 0..<40 {
            let fy = frac(Double(i) * 0.618 + 0.05)
            let y = y0 + fy * fy * (h - y0)
            let cx = (glintX ?? frac(Double(i) * 0.37 + 0.2)) * w + (frac(Double(i) * 0.733) - 0.5) * w * (0.15 + 0.6 * fy)
            let len = (6 + 30 * fy) * (glintX == nil ? 0.7 : 1.2)
            let a = (glintX == nil ? 0.18 : 0.35) * (0.5 + 0.5 * sin(t * 0.8 + Double(i) * 2.1))
            var l = Path()
            l.move(to: CGPoint(x: cx - len, y: y)); l.addLine(to: CGPoint(x: cx + len, y: y))
            ctx.stroke(l, with: .color(Color.white.opacity(a)), lineWidth: 1 + fy)
        }
    }

    /// Koh Samui from painted layers, back to front: the evening sky; the sea and the Ang Thong
    /// islands drifting slowly together (easing to a stop, never repeating); Wat Phra Yai, the
    /// Big Buddha, passing once from right to left through the middle and late part of the game;
    /// and the lift-off beach, which slides away at the start. `progress` is how far through the
    /// game you are, 0 to 1, and only ever goes forward.
    private func paintedSamui(_ ctx: inout GraphicsContext, w: Double, h: Double, s: Double, t: Double, progress p: Double) {
        let hz = Place.samuiHorizon * h
        if let sky = PlaceArt.image("samui_sky") {
            // fills to just past the horizon, its bottom on the horizon, drifting slowly
            PlaceArt.sky(&ctx, sky, w: w, bottom: hz + 0.02 * h, travel: farTravel(s, p))
        }
        // the islands strip: 404 of its rows would be 0.24 of the screen; horizon at row 233
        let k = 0.24 * h / 404
        let stripW = 3052 * k
        let maxOff = max(0, stripW - w)
        let ox = maxOff * farTravel(s, p)
        if let sea = PlaceArt.image("samui_sea") {
            let top = hz + 17 * k - 1
            ctx.draw(Image(uiImage: sea), in: CGRect(x: -ox, y: top, width: stripW, height: h - top + 2))
        }
        if let isl = PlaceArt.image("samui_islands") {
            ctx.draw(Image(uiImage: isl), in: CGRect(x: -ox, y: hz - 233 * k, width: stripW, height: 253 * k))
        }
        let lm = Place.samuiLandmarkFrame(w: w, h: h, progress: p)
        if Double(lm.maxX) > 0 && Double(lm.minX) < w, let img = PlaceArt.image("samui_landmark") {
            ctx.draw(Image(uiImage: img), in: lm)
        }
        if let beach = PlaceArt.image("samui_beach") {
            // its left end is cut, so it starts past the left edge and only ever moves left. Its
            // sand sits on the balloon's ground line, and its own water fades into the sea below.
            let bh = 0.50 * h, bw = bh * 1.5
            let x = -0.07 * w - s * 0.20 * w
            let bottom = (Place.ground + 0.02) * h + 0.08 * bh
            if x + bw > 0 { ctx.draw(Image(uiImage: beach), in: CGRect(x: x, y: bottom - bh, width: bw, height: bh)) }
        }
    }

    static let samuiHorizon = 0.77

    /// Rio from painted layers, back to front: the clear morning sky; the sea and the far strip
    /// (Sugarloaf with its cable car, then Dois Irmãos and Pedra da Gávea) drifting slowly
    /// together, since the sea carries their reflections; Corcovado with Christ the Redeemer
    /// passing once from right to left through the middle and late game; and Ipanema, the
    /// lift-off beach, which slides away at the start.
    private func paintedRio(_ ctx: inout GraphicsContext, w: Double, h: Double, s: Double, progress p: Double) {
        let hz = 0.77 * h
        if let sky = PlaceArt.image("rio_sky") {
            PlaceArt.sky(&ctx, sky, w: w, bottom: hz + 0.02 * h, travel: farTravel(s, p))
        }
        // the far strip: 1912 of its rows would fill the screen; horizon at row 444
        let k = h / 1912
        let stripW = 3012 * k
        let ox = max(0, stripW - w) * farTravel(s, p)
        if let sea = PlaceArt.image("rio_sea") {
            let top = hz + 12 * k
            ctx.draw(Image(uiImage: sea), in: CGRect(x: -ox, y: top, width: stripW, height: h - top + 2))
        }
        if let far = PlaceArt.image("rio_far") {
            ctx.draw(Image(uiImage: far), in: CGRect(x: -ox, y: hz - 444 * k, width: stripW, height: 464 * k))
        }
        let lm = Place.rioLandmarkFrame(w: w, h: h, progress: p)
        if Double(lm.maxX) > 0 && Double(lm.minX) < w, let img = PlaceArt.image("rio_landmark") {
            ctx.draw(Image(uiImage: img), in: lm)
        }
        if let beach = PlaceArt.image("rio_beach") {
            // its left end is cut, so it starts past the left edge and only ever moves left; its
            // sand sits on the balloon's ground line and its water fades into the sea below
            let bh = 0.50 * h, bw = bh * 1.5
            let x = -0.03 * w - s * 0.20 * w
            let top = (Place.ground + 0.02) * h - bh * 835 / 1024
            if x + bw > 0 { ctx.draw(Image(uiImage: beach), in: CGRect(x: x, y: top, width: bw, height: bh)) }
        }
    }

    /// Corcovado on screen: 0.44 of the screen tall (a little smaller than the mock-up's 0.48, to
    /// leave room above Christ for the balloon on the smallest iPhones), waterline at 0.855,
    /// crossing from just off the right edge at 12% of the way through the game to off the left at 88%.
    static func rioLandmarkFrame(w: Double, h: Double, progress p: Double) -> CGRect {
        let k = 0.44 * h / 1024
        let lw = 1536 * k, lh = 1024 * k
        let u = min(1, max(0, (p - 0.12) / 0.76))
        let x = w * 1.15 - u * (w * 1.15 + lw + 20)
        return CGRect(x: x, y: 0.855 * h - 870 * k, width: lw, height: lh)
    }

    /// Christ the Redeemer himself, arms and pedestal, on screen; nil while he isn't.
    static func rioStatue(w: Double, h: Double, progress p: Double) -> CGRect? {
        let f = rioLandmarkFrame(w: w, h: h, progress: p)
        let k = f.height / 1024
        let r = CGRect(x: Double(f.minX) + 462 * k, y: Double(f.minY) + 86 * k, width: 244 * k, height: 270 * k)
        return Double(r.maxX) > 0 && Double(r.minX) < w ? r : nil
    }

    /// Where the temple island sits on screen: 0.44 of the screen tall, its waterline at 0.855,
    /// crossing from just off the right edge at 12% of the way through the game to just off the
    /// left at 88%.
    static func samuiLandmarkFrame(w: Double, h: Double, progress p: Double) -> CGRect {
        let k = 0.44 * h / 1024
        let lw = 1536 * k, lh = 1024 * k
        let u = min(1, max(0, (p - 0.12) / 0.76))
        let x = w * 1.15 - u * (w * 1.15 + lw + 20)
        return CGRect(x: x, y: 0.855 * h - 873 * k, width: lw, height: lh)
    }

    /// Lake Tahoe on a clear winter morning: now and then a speck of snow on the close-up's rail
    /// caps, rocks and wall catches the sun. The glints sit on the snow itself and pass with it,
    /// low on the screen and never in the open sky, and fade out as the close-up leaves. Each one
    /// brightens and fades over a few seconds, far slower than any flash. Still with Reduce Motion.
    private static let tahoeGlints: [(Double, Double)] = [(37, 980), (58, 794), (227, 872), (379, 705), (426, 984),
        (507, 703), (527, 794), (607, 984), (729, 988), (748, 792), (783, 893), (952, 968), (1101, 754), (1199, 923),
        (1270, 886), (1354, 833)]

    func snowSparkle(_ ctx: inout GraphicsContext, w: Double, h: Double, t: Double, progress p: Double, scroll: Double) {
        guard let bay = PaintedBay.of(self) else { return }
        let nh = bay.nearHeight * h, nw = nh * 1.5
        let nx = bay.nearX0 * w - scroll * bay.nearSpeed * w, ny = h - nh
        // fades as the close-up slides away
        let shown = min(1, max(0, (nx + nw - 0.15 * w) / (0.45 * w)))
        guard shown > 0.01 else { return }
        let tt = UIAccessibility.isReduceMotionEnabled ? 2.0 : t
        let k = nh / 1024, m = min(w, h)
        for (i, g) in Place.tahoeGlints.enumerated() {
            let x = nx + g.0 * k, y = ny + g.1 * k
            guard x > -10, x < w + 10 else { continue }
            let seed = Double(i)
            // a slow swell, bright only for a short part of each cycle, so few glint at once
            let ph = sin(tt * (0.35 + 0.25 * frac(seed * 0.29)) + seed * 2.3)
            let tw = max(0, (ph - 0.55) / 0.45)
            guard tw > 0.01 else { continue }
            let a = 0.55 * tw * tw * shown
            let r = m * 0.004
            ctx.fill(Path(ellipseIn: CGRect(x: x - r * 3, y: y - r * 3, width: r * 6, height: r * 6)),
                     with: .radialGradient(Gradient(colors: [Color.white.opacity(a * 0.5), .clear]),
                                           center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r * 3))
            ctx.fill(Path(ellipseIn: CGRect(x: x - r * 0.6, y: y - r * 0.6, width: r * 1.2, height: r * 1.2)), with: .color(Color.white.opacity(a)))
        }
    }

    /// The sacred landmark of a place, on screen, that nothing may pass in front of or cover:
    /// lanterns, gates, birds, kites, popping, sparks, text and the balloon all keep clear of it.
    /// Koh Samui has the Big Buddha; Rio's Christ the Redeemer goes here next. nil when the place
    /// has none, or it isn't on screen.
    func keepClear(w: Double, h: Double, progress p: Double, scroll: Double = 0) -> CGRect? {
        switch self {
        case .kohSamui: return PlaceArt.has("samui_sky") ? Place.samuiStatue(w: w, h: h, progress: p) : nil
        case .rio: return PlaceArt.has("rio_sky") ? Place.rioStatue(w: w, h: h, progress: p) : nil
        default:
            guard let bay = PaintedBay.of(self), PlaceArt.has(bay.prefix + "_sky") else { return nil }
            let a = bay.sacred(w: w, h: h, progress: p), b = bay.farSacred(w: w, h: h, scroll: scroll, progress: p)
            if let a = a, let b = b { return a.union(b) }
            return a ?? b
        }
    }

    /// The Buddha himself, with his halo wheel and arms, on screen; nil while he isn't.
    static func samuiStatue(w: Double, h: Double, progress p: Double) -> CGRect? {
        let f = samuiLandmarkFrame(w: w, h: h, progress: p)
        let k = f.height / 1024
        let r = CGRect(x: Double(f.minX) + 880 * k, y: Double(f.minY) + 225 * k, width: 466 * k, height: 390 * k)
        return Double(r.maxX) > 0 && Double(r.minX) < w ? r : nil
    }

    /// screen x of something that repeats every `period` screen widths and slides at `speed`

    /// Other balloons, far away, drifting at their own pace.
    func otherBalloons(_ ctx: inout GraphicsContext, w: Double, h: Double, scroll: Double, t: Double) {
        let m = min(w, h)
        let hues: [(Double, Double, Double)] = [(0.95, 0.42, 0.40), (0.98, 0.78, 0.30), (0.40, 0.75, 0.85), (0.62, 0.45, 0.85), (0.35, 0.78, 0.50)]
        let bay = PaintedBay.of(self).flatMap { PlaceArt.has($0.prefix + "_sky") ? $0 : nil }
        let count = bay?.otherBalloons ?? 5
        for i in 0..<count {
            let seed = Double(i)
            let depth = 0.35 + 0.65 * frac(seed * 0.618 + 0.21)            // 0.35 far, 1 nearer
            let x = flowX(loopX(frac(seed * 0.377 + 0.1) * 1.6, scroll + t * 0.006 * (1 + seed * 0.2), 0.02 + 0.04 * depth, 1.6, w), w)
            let lowest = self == .kohSamui || self == .rio || self == .manila || self == .cappadocia ? 0.20 : 0.38   // high, clear of the sacred landmarks
            var y = (0.22 + lowest * frac(seed * 0.83 + 0.4)) * h + 6 * sin(t * 0.3 + seed)
            // Cappadocia at dawn: the other balloons lift off around you and rise through the flight
            if bay?.othersRise == true {
                let rise = frac(seed * 0.29 + scroll * 0.004 * (0.6 + depth))
                y = (0.62 - 0.46 * rise) * h + 4 * sin(t * 0.3 + seed)
            }
            let r = m * 0.012 * (0.6 + 1.2 * depth)
            let (cr, cg, cb) = hues[i % hues.count]
            if bay != nil {
                // a shaded envelope with its gores and a basket, faded by distance
                let img = PaintedBay.farBalloon(i % hues.count, hues[i % hues.count])
                var g = ctx
                g.opacity = 0.55 + 0.45 * depth
                g.draw(Image(uiImage: img), in: CGRect(x: x - r * 1.05, y: y - r * 1.05, width: r * 2.1, height: r * 2.1 * 1.42))
                continue
            }
            let haze = night ? 0.35 : 0.45 * (1 - depth) + 0.15
            if night {
                ctx.fill(Path(ellipseIn: CGRect(x: x - r * 2.5, y: y - r * 1.2, width: r * 5, height: r * 5)),
                         with: .radialGradient(Gradient(colors: [rgb(1, 0.7, 0.35, 0.35), .clear]), center: CGPoint(x: x, y: y + r), startRadius: 0, endRadius: r * 2.5))
            }
            var env = Path()
            env.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2.2))
            ctx.fill(env, with: .linearGradient(Gradient(colors: [rgb(cr, cg, cb, 0.95 - haze), rgb(cr * 0.6, cg * 0.6, cb * 0.6, 0.95 - haze)]),
                                                startPoint: CGPoint(x: x - r, y: y - r), endPoint: CGPoint(x: x + r, y: y + r)))
            ctx.fill(Path(CGRect(x: x - r * 0.18, y: y + r * 1.55, width: r * 0.36, height: r * 0.3)), with: .color(rgb(0.3, 0.2, 0.12, 0.8 - haze)))
        }
    }

    private func loopX(_ x0: Double, _ s: Double, _ speed: Double, _ period: Double, _ w: Double) -> Double {
        (pmod(x0 - s * speed + 0.4, period) - 0.4) * w
    }

    private func palm(_ ctx: inout GraphicsContext, x: Double, y: Double, height hh: Double, lean: Double, t: Double, dark: Bool = false) {
        let top = CGPoint(x: x + lean * hh, y: y - hh)
        var trunk = Path()
        trunk.move(to: CGPoint(x: x, y: y))
        trunk.addQuadCurve(to: top, control: CGPoint(x: x + lean * hh * 0.2, y: y - hh * 0.55))
        ctx.stroke(trunk, with: .color(dark ? rgb(0.08, 0.06, 0.10) : rgb(0.45, 0.33, 0.20)), style: StrokeStyle(lineWidth: max(2, hh * 0.06), lineCap: .round))
        let sway = 0.06 * sin(t * 0.7 + x)
        for k in 0..<8 {
            let a = Double(k) / 8 * 2 * Double.pi + sway
            let len = hh * (0.38 + 0.08 * sin(Double(k) * 1.7))
            let tip = CGPoint(x: Double(top.x) + cos(a) * len, y: Double(top.y) + sin(a) * len * 0.45 + len * 0.35)
            var f = Path()
            f.move(to: top)
            f.addQuadCurve(to: tip, control: CGPoint(x: Double(top.x) + cos(a) * len * 0.6, y: Double(top.y) - len * 0.25))
            ctx.stroke(f, with: .color(dark ? rgb(0.06, 0.07, 0.08) : rgb(0.12, 0.42, 0.22)), style: StrokeStyle(lineWidth: max(2, hh * 0.05), lineCap: .round))
        }
    }

    private func sand(_ ctx: inout GraphicsContext, w: Double, h: Double, light: Color, dark: Color) {
        var p = Path()
        let y0 = Place.ground * h
        p.move(to: CGPoint(x: 0, y: h + 4))
        var x = 0.0
        while x <= w + 6 {
            p.addLine(to: CGPoint(x: x, y: y0 + 6 * sin(x / w * 5.3) + 4 * sin(x / w * 13.1)))
            x += 6
        }
        p.addLine(to: CGPoint(x: w, y: h + 4))
        p.closeSubpath()
        ctx.fill(p, with: .linearGradient(Gradient(colors: [light, dark]), startPoint: CGPoint(x: 0, y: y0), endPoint: CGPoint(x: 0, y: h)))
    }

    // MARK: places

    private func bigSur(_ ctx: inout GraphicsContext, w: Double, h: Double, s: Double, t: Double) {
        // coast range, hazy blue, rising toward the left
        ridge(&ctx, w: w, h: h, base: 0.70, amp: 0.20, seed: 1.2, shift: s * 0.02,
              top: rgb(0.48, 0.58, 0.70), bottom: rgb(0.40, 0.50, 0.60), shape: { 1.3 - 0.9 * $0 })
        water(&ctx, w: w, h: h, top: rgb(0.22, 0.48, 0.66), deep: rgb(0.06, 0.22, 0.38), t: t, glintX: 0.78)
        // the headlands and Bixby Creek Bridge
        let bx = loopX(0.55, s, 0.08, 2.2, w)
        let span = 0.55 * w, deckY = 0.625 * h, footY = 0.72 * h
        var cliffL = Path()
        cliffL.move(to: CGPoint(x: bx - span * 0.75, y: footY + 0.04 * h))
        cliffL.addLine(to: CGPoint(x: bx - span * 0.65, y: deckY - 0.01 * h))
        cliffL.addLine(to: CGPoint(x: bx - span * 0.02, y: deckY + 0.004 * h))
        cliffL.addLine(to: CGPoint(x: bx + 0.04 * span, y: footY + 0.06 * h))
        cliffL.closeSubpath()
        var cliffR = Path()
        cliffR.move(to: CGPoint(x: bx + span * 0.96, y: footY + 0.06 * h))
        cliffR.addLine(to: CGPoint(x: bx + span * 1.02, y: deckY + 0.004 * h))
        cliffR.addLine(to: CGPoint(x: bx + span * 1.6, y: deckY - 0.03 * h))
        cliffR.addLine(to: CGPoint(x: bx + span * 1.7, y: footY + 0.06 * h))
        cliffR.closeSubpath()
        for c in [cliffL, cliffR] {
            ctx.fill(c, with: .linearGradient(Gradient(colors: [rgb(0.30, 0.42, 0.26), rgb(0.42, 0.34, 0.26)]),
                                              startPoint: CGPoint(x: 0, y: deckY), endPoint: CGPoint(x: 0, y: footY + 0.05 * h)))
        }
        let concrete = rgb(0.90, 0.88, 0.82)
        var arch = Path()
        arch.move(to: CGPoint(x: bx + span * 0.04, y: footY))
        arch.addQuadCurve(to: CGPoint(x: bx + span * 0.96, y: footY), control: CGPoint(x: bx + span * 0.5, y: deckY - 0.03 * h))
        ctx.stroke(arch, with: .color(concrete), lineWidth: max(2, w * 0.008))
        var deck = Path()
        deck.move(to: CGPoint(x: bx - span * 0.02, y: deckY)); deck.addLine(to: CGPoint(x: bx + span * 1.02, y: deckY))
        ctx.stroke(deck, with: .color(concrete), lineWidth: max(2, w * 0.007))
        for k in 1..<12 {
            let f = Double(k) / 12
            let x = bx + span * (0.04 + 0.92 * f)
            // the arch is a quadratic curve, so its height at this column is easy to find
            let archY = (1 - f) * (1 - f) * footY + 2 * f * (1 - f) * (deckY - 0.03 * h) + f * f * footY
            var col = Path()
            col.move(to: CGPoint(x: x, y: deckY)); col.addLine(to: CGPoint(x: x, y: archY))
            ctx.stroke(col, with: .color(concrete.opacity(0.85)), lineWidth: max(1, w * 0.003))
        }
        // near clifftop with wind-shaped cypress
        ridge(&ctx, w: w, h: h, base: Place.ground + 0.02, amp: 0.05, seed: 3.1, shift: s * 0.25,
              top: rgb(0.40, 0.52, 0.28), bottom: rgb(0.22, 0.30, 0.16))
        for k in 0..<2 {
            let x = loopX(0.15 + 0.9 * Double(k), s, 0.25, 1.9, w)
            let y = Place.ground * h + 6
            var trunk = Path()
            trunk.move(to: CGPoint(x: x, y: y)); trunk.addLine(to: CGPoint(x: x + 8, y: y - 0.07 * h))
            ctx.stroke(trunk, with: .color(rgb(0.25, 0.18, 0.12)), lineWidth: 4)
            for (dx, dy, rx, ry) in [(-20.0, -0.085, 46.0, 12.0), (14.0, -0.095, 40.0, 11.0), (-2.0, -0.11, 30.0, 9.0)] {
                ctx.fill(Path(ellipseIn: CGRect(x: x + dx - rx, y: y + dy * h - ry, width: rx * 2, height: ry * 2)),
                         with: .color(rgb(0.12, 0.26, 0.16)))
            }
        }
    }

    private func stPete(_ ctx: inout GraphicsContext, w: Double, h: Double, s: Double, t: Double) {
        // drawn only if the painted downtown and pier are missing: the bay and a beach with palms
        water(&ctx, w: w, h: h, top: rgb(0.40, 0.72, 0.78), deep: rgb(0.08, 0.40, 0.50), t: t, glintX: nil)
        sand(&ctx, w: w, h: h, light: rgb(0.97, 0.92, 0.80), dark: rgb(0.86, 0.78, 0.62))
        for k in 0..<3 {
            let x = loopX(0.1 + 0.55 * Double(k), s, 0.25, 1.7, w)
            palm(&ctx, x: x, y: Place.ground * h + 8, height: 0.12 * h * (0.8 + 0.2 * Double(k % 2)), lean: 0.18 - 0.12 * Double(k), t: t)
        }
    }

    private func kohSamui(_ ctx: inout GraphicsContext, w: Double, h: Double, s: Double, t: Double) {
        // limestone islands of Ang Thong on the horizon
        for k in 0..<3 {
            let x = loopX(0.2 + 0.45 * Double(k), s, 0.03, 1.6, w)
            var isl = Path()
            let r = (0.07 + 0.03 * Double(k)) * w
            isl.move(to: CGPoint(x: x - r, y: Place.horizon * h))
            isl.addCurve(to: CGPoint(x: x + r, y: Place.horizon * h), control1: CGPoint(x: x - r * 0.6, y: (Place.horizon - 0.07) * h),
                         control2: CGPoint(x: x + r * 0.3, y: (Place.horizon - 0.08) * h))
            ctx.fill(isl, with: .color(rgb(0.36, 0.55, 0.52)))
        }
        water(&ctx, w: w, h: h, top: rgb(0.30, 0.82, 0.80), deep: rgb(0.04, 0.50, 0.62), t: t, glintX: 0.82)
        // the Big Buddha, gold on his hill
        let bx = loopX(0.62, s, 0.08, 2.0, w)
        var hill = Path()
        hill.move(to: CGPoint(x: bx - 0.22 * w, y: 0.73 * h))
        hill.addQuadCurve(to: CGPoint(x: bx + 0.22 * w, y: 0.73 * h), control: CGPoint(x: bx, y: 0.60 * h))
        ctx.fill(hill, with: .linearGradient(Gradient(colors: [rgb(0.24, 0.55, 0.28), rgb(0.12, 0.36, 0.18)]),
                                             startPoint: CGPoint(x: 0, y: 0.62 * h), endPoint: CGPoint(x: 0, y: 0.73 * h)))
        let gold = Gradient(colors: [rgb(1.0, 0.92, 0.55), rgb(0.92, 0.70, 0.20), rgb(0.62, 0.42, 0.10)])
        let u = 0.012 * h
        let baseY = 0.66 * h
        ctx.fill(Path(roundedRect: CGRect(x: bx - 3.2 * u, y: baseY - 0.8 * u, width: 6.4 * u, height: 1.6 * u), cornerRadius: u * 0.6),
                 with: .linearGradient(gold, startPoint: CGPoint(x: bx - 3 * u, y: baseY - u), endPoint: CGPoint(x: bx + 3 * u, y: baseY + u)))
        ctx.fill(Path(ellipseIn: CGRect(x: bx - 2.6 * u, y: baseY - 2.6 * u, width: 5.2 * u, height: 2.6 * u)),
                 with: .linearGradient(gold, startPoint: CGPoint(x: bx - 2 * u, y: baseY - 3 * u), endPoint: CGPoint(x: bx + 2 * u, y: baseY)))
        ctx.fill(Path(roundedRect: CGRect(x: bx - 1.3 * u, y: baseY - 5.6 * u, width: 2.6 * u, height: 3.6 * u), cornerRadius: u),
                 with: .linearGradient(gold, startPoint: CGPoint(x: bx - u, y: baseY - 6 * u), endPoint: CGPoint(x: bx + u, y: baseY - 2 * u)))
        ctx.fill(Path(ellipseIn: CGRect(x: bx - 0.9 * u, y: baseY - 7.4 * u, width: 1.8 * u, height: 2 * u)),
                 with: .linearGradient(gold, startPoint: CGPoint(x: bx - u, y: baseY - 7.5 * u), endPoint: CGPoint(x: bx + u, y: baseY - 5.5 * u)))
        var tip = Path()
        tip.move(to: CGPoint(x: bx - 0.35 * u, y: baseY - 7.2 * u)); tip.addLine(to: CGPoint(x: bx, y: baseY - 8.6 * u))
        tip.addLine(to: CGPoint(x: bx + 0.35 * u, y: baseY - 7.2 * u)); tip.closeSubpath()
        ctx.fill(tip, with: .color(rgb(0.95, 0.78, 0.30)))
        // a longtail boat
        let lx = loopX(0.3, s, 0.15, 1.5, w), ly = 0.76 * h + 2 * sin(t * 0.9)
        var hull = Path()
        hull.move(to: CGPoint(x: lx - 30, y: ly)); hull.addQuadCurve(to: CGPoint(x: lx + 34, y: ly - 10), control: CGPoint(x: lx + 6, y: ly + 7))
        hull.addLine(to: CGPoint(x: lx - 30, y: ly - 3)); hull.closeSubpath()
        ctx.fill(hull, with: .color(rgb(0.45, 0.28, 0.16)))
        for (i, c) in [rgb(0.95, 0.3, 0.3), rgb(0.3, 0.6, 0.95), rgb(1, 0.85, 0.3)].enumerated() {
            var rib = Path()
            rib.move(to: CGPoint(x: lx + 34, y: ly - 10)); rib.addLine(to: CGPoint(x: lx + 30 - Double(i) * 3, y: ly - 18 + Double(i) * 2))
            ctx.stroke(rib, with: .color(c), lineWidth: 1.5)
        }
        sand(&ctx, w: w, h: h, light: rgb(0.99, 0.96, 0.88), dark: rgb(0.92, 0.85, 0.70))
        for k in 0..<3 {
            let x = loopX(0.05 + 0.5 * Double(k), s, 0.25, 1.6, w)
            palm(&ctx, x: x, y: Place.ground * h + 8, height: 0.15 * h, lean: 0.35 - 0.25 * Double(k % 2), t: t)
        }
    }

    private func rio(_ ctx: inout GraphicsContext, w: Double, h: Double, s: Double, t: Double) {
        // Corcovado, with the statue of Christ the Redeemer on its summit
        let cx = loopX(0.18, s, 0.03, 1.8, w)
        var cor = Path()
        cor.move(to: CGPoint(x: cx - 0.25 * w, y: Place.horizon * h))
        cor.addCurve(to: CGPoint(x: cx, y: 0.47 * h), control1: CGPoint(x: cx - 0.12 * w, y: 0.66 * h), control2: CGPoint(x: cx - 0.04 * w, y: 0.5 * h))
        cor.addCurve(to: CGPoint(x: cx + 0.3 * w, y: Place.horizon * h), control1: CGPoint(x: cx + 0.05 * w, y: 0.52 * h), control2: CGPoint(x: cx + 0.14 * w, y: 0.66 * h))
        cor.closeSubpath()
        ctx.fill(cor, with: .linearGradient(Gradient(colors: [rgb(0.30, 0.42, 0.40), rgb(0.20, 0.34, 0.28)]),
                                            startPoint: CGPoint(x: 0, y: 0.47 * h), endPoint: CGPoint(x: 0, y: Place.horizon * h)))
        let u = 0.006 * h
        ctx.fill(Path(CGRect(x: cx - 0.5 * u, y: 0.47 * h - 5 * u, width: u, height: 5 * u)), with: .color(rgb(0.95, 0.94, 0.9)))
        ctx.fill(Path(CGRect(x: cx - 2.4 * u, y: 0.47 * h - 4.2 * u, width: 4.8 * u, height: 0.7 * u)), with: .color(rgb(0.95, 0.94, 0.9)))
        ctx.fill(Path(ellipseIn: CGRect(x: cx - 0.55 * u, y: 0.47 * h - 6 * u, width: 1.1 * u, height: 1.1 * u)), with: .color(rgb(0.95, 0.94, 0.9)))
        water(&ctx, w: w, h: h, top: rgb(0.26, 0.48, 0.66), deep: rgb(0.08, 0.24, 0.42), t: t, glintX: 0.3)
        // Sugarloaf and Urca, with the cable car line
        let sx = loopX(0.66, s, 0.07, 2.0, w)
        func dome(_ x: Double, _ hw: Double, _ top: Double) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: x - hw, y: 0.72 * h))
            p.addCurve(to: CGPoint(x: x, y: top * h), control1: CGPoint(x: x - hw * 0.9, y: (top + 0.04) * h), control2: CGPoint(x: x - hw * 0.5, y: top * h))
            p.addCurve(to: CGPoint(x: x + hw, y: 0.72 * h), control1: CGPoint(x: x + hw * 0.5, y: top * h), control2: CGPoint(x: x + hw * 0.9, y: (top + 0.04) * h))
            p.closeSubpath()
            return p
        }
        let rock = GraphicsContext.Shading.linearGradient(Gradient(colors: [rgb(0.48, 0.46, 0.44), rgb(0.24, 0.36, 0.26)]),
                                                          startPoint: CGPoint(x: 0, y: 0.52 * h), endPoint: CGPoint(x: 0, y: 0.72 * h))
        ctx.fill(dome(sx + 0.17 * w, 0.06 * w, 0.62), with: rock)
        ctx.fill(dome(sx, 0.085 * w, 0.52), with: rock)
        var cable = Path()
        cable.move(to: CGPoint(x: sx + 0.17 * w, y: 0.62 * h)); cable.addQuadCurve(to: CGPoint(x: sx + 0.01 * w, y: 0.525 * h), control: CGPoint(x: sx + 0.09 * w, y: 0.59 * h))
        ctx.stroke(cable, with: .color(rgb(0.15, 0.15, 0.18, 0.7)), lineWidth: 1)
        // the city at the shore
        for k in 0..<26 {
            let x = loopX(Double(k) * 0.07, s, 0.12, 1.82, w)
            let bh = (0.012 + 0.02 * frac(Double(k) * 0.618)) * h
            ctx.fill(Path(CGRect(x: x, y: 0.735 * h - bh, width: 0.05 * w, height: bh + 4)), with: .color(rgb(0.92, 0.88, 0.82)))
        }
        // Copacabana: sand and the wave-pattern promenade
        sand(&ctx, w: w, h: h, light: rgb(0.98, 0.90, 0.74), dark: rgb(0.90, 0.80, 0.62))
        var wave = Path()
        var x = 0.0
        let off = s * 0.25 * w
        wave.move(to: CGPoint(x: 0, y: 0.9 * h))
        while x <= w + 4 { wave.addLine(to: CGPoint(x: x, y: 0.9 * h + 5 * sin((x + off) / 14))); x += 3 }
        ctx.stroke(wave, with: .color(rgb(0.12, 0.12, 0.14)), lineWidth: 3)
        for k in 0..<2 {
            palm(&ctx, x: loopX(0.2 + 0.7 * Double(k), s, 0.25, 1.7, w), y: Place.ground * h + 10, height: 0.13 * h, lean: 0.1, t: t)
        }
    }

    private func manila(_ ctx: inout GraphicsContext, w: Double, h: Double, s: Double, t: Double) {
        // the hills of Bataan across the bay, faint in the haze
        ridge(&ctx, w: w, h: h, base: 0.70, amp: 0.05, seed: 0.4, shift: s * 0.02,
              top: rgb(0.48, 0.30, 0.44), bottom: rgb(0.48, 0.30, 0.44), shape: { 1.2 - $0 })
        water(&ctx, w: w, h: h, top: rgb(0.95, 0.55, 0.30), deep: rgb(0.20, 0.12, 0.25), t: t, glintX: 0.55)
        // ships at anchor
        for k in 0..<3 {
            let x = loopX(0.2 + 0.4 * Double(k), s, 0.04, 1.6, w), y = 0.705 * h
            ctx.fill(Path(CGRect(x: x, y: y - 4, width: 28, height: 4)), with: .color(rgb(0.15, 0.08, 0.14)))
            ctx.fill(Path(CGRect(x: x + 18, y: y - 9, width: 6, height: 5)), with: .color(rgb(0.15, 0.08, 0.14)))
        }
        // the skyline along Roxas Boulevard
        for k in 0..<14 {
            let x = loopX(0.55 + Double(k) * 0.055, s, 0.10, 2.0, w)
            let bh = (0.03 + 0.07 * frac(Double(k) * 0.618 + 0.3)) * h
            let bw = (0.03 + 0.02 * frac(Double(k) * 0.37)) * w
            ctx.fill(Path(CGRect(x: x, y: 0.76 * h - bh, width: bw, height: bh)), with: .color(rgb(0.16, 0.10, 0.22)))
            for j in 0..<Int(bh / 9) where (j + k) % 3 == 0 {
                ctx.fill(Path(CGRect(x: x + bw * 0.3, y: 0.76 * h - bh + 4 + Double(j) * 9, width: 3, height: 2)), with: .color(rgb(1, 0.82, 0.5, 0.6)))
            }
        }
        // the Baywalk seawall and its palms, dark against the sunset
        ctx.fill(Path(CGRect(x: 0, y: Place.ground * h, width: w, height: h * 0.2 + 4)),
                 with: .linearGradient(Gradient(colors: [rgb(0.22, 0.12, 0.20), rgb(0.10, 0.06, 0.12)]),
                                       startPoint: CGPoint(x: 0, y: Place.ground * h), endPoint: CGPoint(x: 0, y: h)))
        for k in 0..<4 {
            palm(&ctx, x: loopX(0.05 + 0.32 * Double(k), s, 0.25, 1.3, w), y: Place.ground * h + 4, height: 0.14 * h, lean: 0.08, t: t, dark: true)
        }
    }

    private func cappadocia(_ ctx: inout GraphicsContext, w: Double, h: Double, s: Double, t: Double) {
        // other balloons far off, drifting at dawn
        for k in 0..<9 {
            let x = loopX(Double(k) * 0.21 + 0.05, s, 0.02, 1.9, w) + 10 * sin(t * 0.1 + Double(k))
            let y = (0.25 + 0.35 * frac(Double(k) * 0.618)) * h + 6 * sin(t * 0.15 + Double(k) * 2)
            let r = (0.010 + 0.008 * frac(Double(k) * 0.37)) * min(w, h)
            let hue = frac(Double(k) * 0.23)
            ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2.2)),
                     with: .color(Color(hue: hue, saturation: 0.6, brightness: 0.75).opacity(0.85)))
            ctx.fill(Path(ellipseIn: CGRect(x: x - r * 0.3, y: y + r * 1.4, width: r * 0.6, height: r * 0.4)),
                     with: .color(rgb(1, 0.75, 0.4, 0.8)))
        }
        ridge(&ctx, w: w, h: h, base: 0.71, amp: 0.06, seed: 2.2, shift: s * 0.02,
              top: rgb(0.30, 0.22, 0.32), bottom: rgb(0.22, 0.16, 0.24))
        // fairy chimneys
        for k in 0..<7 {
            let x = loopX(Double(k) * 0.26 + 0.1, s, 0.10, 1.82, w)
            let hh = (0.10 + 0.06 * frac(Double(k) * 0.618)) * h
            chimney(&ctx, x: x, baseY: 0.79 * h, height: hh, width: 0.05 * w, night: true)
        }
        ridge(&ctx, w: w, h: h, base: Place.ground + 0.01, amp: 0.03, seed: 4.4, shift: s * 0.25,
              top: rgb(0.34, 0.26, 0.30), bottom: rgb(0.14, 0.10, 0.14))
    }

    func chimney(_ ctx: inout GraphicsContext, x: Double, baseY: Double, height hh: Double, width bw: Double, night: Bool) {
        var p = Path()
        p.move(to: CGPoint(x: x - bw, y: baseY))
        p.addCurve(to: CGPoint(x: x - bw * 0.22, y: baseY - hh), control1: CGPoint(x: x - bw * 0.6, y: baseY - hh * 0.3), control2: CGPoint(x: x - bw * 0.3, y: baseY - hh * 0.7))
        p.addLine(to: CGPoint(x: x + bw * 0.22, y: baseY - hh))
        p.addCurve(to: CGPoint(x: x + bw, y: baseY), control1: CGPoint(x: x + bw * 0.3, y: baseY - hh * 0.7), control2: CGPoint(x: x + bw * 0.6, y: baseY - hh * 0.3))
        p.closeSubpath()
        let light = night ? rgb(0.62, 0.48, 0.50) : rgb(0.86, 0.70, 0.55)
        let dark = night ? rgb(0.32, 0.24, 0.30) : rgb(0.62, 0.46, 0.36)
        ctx.fill(p, with: .linearGradient(Gradient(colors: [light, dark]), startPoint: CGPoint(x: x - bw, y: baseY - hh), endPoint: CGPoint(x: x + bw, y: baseY)))
        ctx.fill(Path(ellipseIn: CGRect(x: x - bw * 0.42, y: baseY - hh - bw * 0.35, width: bw * 0.84, height: bw * 0.5)),
                 with: .color(night ? rgb(0.26, 0.20, 0.26) : rgb(0.48, 0.36, 0.30)))
    }

    private func grandCanyon(_ ctx: inout GraphicsContext, w: Double, h: Double, s: Double, t: Double) {
        // flat-topped mesas, layer after layer, warmer and sharper as they come closer
        let layers: [(Double, Double, Color, Color, Double)] = [
            (0.62, 0.03, rgb(0.78, 0.62, 0.62), rgb(0.70, 0.52, 0.52), 0.02),
            (0.67, 0.05, rgb(0.86, 0.52, 0.38), rgb(0.66, 0.36, 0.28), 0.05),
            (0.73, 0.06, rgb(0.82, 0.42, 0.26), rgb(0.52, 0.26, 0.18), 0.10),
        ]
        for (i, l) in layers.enumerated() {
            mesa(&ctx, w: w, h: h, base: l.0, amp: l.1, top: l.2, bottom: l.3, shift: s * l.4, seed: Double(i) * 1.9)
        }
        // the Colorado far below
        var river = Path()
        river.move(to: CGPoint(x: 0, y: 0.765 * h))
        var x = 0.0
        while x <= w + 4 { river.addLine(to: CGPoint(x: x, y: 0.765 * h + 6 * sin((x + s * 0.12 * w) / 60))); x += 4 }
        ctx.stroke(river, with: .color(rgb(0.30, 0.55, 0.45, 0.9)), lineWidth: 3)
        mesa(&ctx, w: w, h: h, base: Place.ground + 0.01, amp: 0.03, top: rgb(0.66, 0.36, 0.22), bottom: rgb(0.34, 0.18, 0.12), shift: s * 0.25, seed: 7)
    }

    private func mesa(_ ctx: inout GraphicsContext, w: Double, h: Double, base: Double, amp: Double, top: Color, bottom: Color, shift: Double, seed: Double) {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: h + 4))
        var x = 0.0
        while x <= w + 4 {
            let u = x / w + shift
            // stepped: the wave is quantised into flat tops with steep sides
            let n = 0.5 + 0.5 * sin(u * 5.3 + seed) * cos(u * 2.1 + seed * 0.7)
            let step = (n * 4).rounded(.down) / 4
            p.addLine(to: CGPoint(x: x, y: (base - amp * step * 2) * h))
            x += 4
        }
        p.addLine(to: CGPoint(x: w, y: h + 4))
        p.closeSubpath()
        ctx.fill(p, with: .linearGradient(Gradient(colors: [top, bottom]), startPoint: CGPoint(x: 0, y: (base - amp * 2) * h), endPoint: CGPoint(x: 0, y: h)))
        // strata lines
        var lines = ctx
        lines.clip(to: p)
        for k in 0..<10 {
            let y = (base - amp * 2 + Double(k) * 0.012) * h
            lines.fill(Path(CGRect(x: 0, y: y, width: w, height: 1.5)), with: .color(Color.black.opacity(0.08)))
        }
    }
}


/// Painted art for the places, when it has been added to the app as PNG files. Loaded once.
enum PlaceArt {
    private static var cache: [String: UIImage] = [:]
    private static var missing: Set<String> = []

    static func image(_ name: String) -> UIImage? {
        if let i = cache[name] { return i }
        if missing.contains(name) { return nil }
        // see-through layers are PNG; opaque ones (a sea, a sky) can be JPEG, which is far smaller
        if let url = Bundle.main.url(forResource: name, withExtension: "png") ?? Bundle.main.url(forResource: name, withExtension: "jpg"),
           let i = UIImage(contentsOfFile: url.path) {
            cache[name] = i
            return i
        }
        missing.insert(name)
        return nil
    }

    static func has(_ name: String) -> Bool { image(name) != nil }

    /// Draws an image to cover a rectangle, keeping its shape.
    /// A painted sky with its bottom on `bottom`, drawn wider than the screen so it can drift very
    /// slowly as you fly, less than anything in front of it, without its edge or a repeat ever
    /// showing. `travel` runs 0 to 1 over the flight. With Reduce Motion it stays put.
    @discardableResult
    static func sky(_ ctx: inout GraphicsContext, _ img: UIImage, w: Double, bottom: Double, travel: Double) -> CGRect {
        let ia = Double(img.size.width / max(1, img.size.height))
        let dw = max(w * 1.15, bottom * ia)
        let dh = dw / ia
        let room = dw - w
        let u = UIAccessibility.isReduceMotionEnabled ? 0.5 : min(1, max(0, travel))
        let r = CGRect(x: -room * u, y: bottom - dh, width: dw, height: dh)
        ctx.draw(Image(uiImage: img), in: r)
        return r
    }

    static func fill(_ ctx: inout GraphicsContext, _ img: UIImage, in r: CGRect) {
        let ia = img.size.width / max(1, img.size.height), ra = r.width / max(1, r.height)
        var d = r
        if ia > ra { d.size.width = r.height * ia; d.origin.x = r.midX - d.width / 2 }
        else { d.size.height = r.width / ia; d.origin.y = r.midY - d.height / 2 }
        ctx.draw(Image(uiImage: img), in: d)
    }

    /// A strip that slides left as you fly: `lead` once (if given), then `then` repeating. Each
    /// image is made to join its neighbour without a seam, so no copy is mirrored.
    static func strip(_ ctx: inout GraphicsContext, lead: UIImage?, then tile: UIImage, bottom: Double, height: Double, offset: Double, w: Double) {
        let tw = height * Double(tile.size.width / max(1, tile.size.height))
        guard tw > 1 else { return }
        var x = -offset
        if let l = lead {
            let lw = height * Double(l.size.width / max(1, l.size.height))
            if x + lw > 0 && x < w { ctx.draw(Image(uiImage: l), in: CGRect(x: x, y: bottom - height, width: lw + 0.5, height: height)) }
            x += lw
        }
        if x < -tw { x += floor(-x / tw - 1) * tw }
        let im = Image(uiImage: tile)
        while x < w {
            if x + tw > 0 { ctx.draw(im, in: CGRect(x: x, y: bottom - height, width: tw + 0.5, height: height)) }
            x += tw
        }
    }
}


/// A balloon place painted in five layers, back to front: a sky that ends at the horizon; a sea
/// that carries the far strip's reflections and so drifts with it; the far strip itself, slowest,
/// easing to a stop and never repeating; a landmark that passes once from right to left; and the
/// near lift-off layer, fastest, whose cut left end never shows. Manila is the first; the places
/// still to come reuse it with their own numbers.
struct PaintedBay {
    let prefix: String
    /// the far strip in its own pixels: width, height and the row its waterline is on; `rowsPerScreen`
    /// of its rows fill the screen's height
    let farW: Double, farH: Double, farWater: Double, rowsPerScreen: Double
    /// the sea's top, in far-strip rows below the horizon
    let seaDrop: Double
    /// the landmark: its height as a share of the screen, its waterline row (of 1024), when it
    /// starts across and how much of the game the crossing takes
    let lmHeight: Double, lmWater: Double, lmStart: Double, lmSpan: Double
    /// the sacred part of the landmark, in its pixels (of 1536 by 1024), that nothing covers
    let sacredPx: CGRect
    /// the near layer: its height as a share of the screen, the row (of 1024) that sits on the
    /// balloon's ground line, where it starts (a share of the screen's width) and how fast it goes
    let nearHeight: Double, nearGroundRow: Double, nearX0: Double, nearSpeed: Double
    /// where the landmark's waterline (or foot) sits, as a share of the screen's height
    var lmBaseY = 0.855
    /// a place with no sea: the far strip's ground runs to the bottom of the screen
    var farToBottom = false
    /// a sacred part of the far strip, in its pixels, kept clear while it's on screen
    var farSacredPx: CGRect? = nil
    /// how many other balloons share the sky, and whether they rise as you go (Cappadocia at dawn)
    var otherBalloons = 5, othersRise = false
    /// the near layer's bottom edge sits on the bottom of the screen (Tahoe City's path and its
    /// low wall), instead of its ground row sitting on the balloon's ground line
    var nearToBottom = false
    /// where the basket rests before lift-off on the near layer, as a share of the screen's
    /// height, when that isn't the usual grass line
    var groundLine: Double? = nil
    /// the flight goes the other way: the far strip starts at its right end and slides right, the
    /// landmark comes in from the left, and the close-up's hidden end is off the right edge
    var flowsRight = false
    /// a far strip too wide for one image, cut into this many pieces (prefix_far_1 ...), each
    /// `tilePx` wide plus a 2-pixel overlap; the sea is cut the same way (prefix_sea_1 ...)
    var farTiles = 0, tilePx = 1745.0
    /// the strip's column that sits in the middle of the screen at the finish, when the strip
    /// carries on past what the flight should end on (Big Sur ends on Bixby Bridge)
    var farEndPx: Double? = nil

    static func of(_ place: Place) -> PaintedBay? {
        switch place {
        case .cappadocia:
            // Uchisar Castle leads the far strip, then Rose Valley and Mount Erciyes; Pasabag's
            // fairy chimneys pass once after the castle; the launch field with its cave house
            var bay = PaintedBay(prefix: "cappadocia", farW: 3279, farH: 697, farWater: 284, rowsPerScreen: 1912,
                                 seaDrop: 0, lmHeight: 0.47, lmWater: 985, lmStart: 0.20, lmSpan: 0.62,
                                 sacredPx: CGRect(x: 70, y: 100, width: 1400, height: 800),
                                 nearHeight: 0.46, nearGroundRow: 850, nearX0: -0.12, nearSpeed: 0.24)
            bay.lmBaseY = 0.965
            bay.farToBottom = true
            bay.farSacredPx = CGRect(x: 360, y: 28, width: 520, height: 290)
            bay.otherBalloons = 9
            bay.othersRise = true
            return bay
        case .manila:
            // Strata 2000 leads the far strip, then Makati; Fort Santiago and Manila Cathedral pass
            // once after Strata has had its moment; the Baywalk seawall with its jeepney and bangka
            return PaintedBay(prefix: "manila", farW: 3002, farH: 652, farWater: 634, rowsPerScreen: 1912,
                              seaDrop: 12, lmHeight: 0.42, lmWater: 905, lmStart: 0.20, lmSpan: 0.62,
                              sacredPx: CGRect(x: 500, y: 12, width: 690, height: 720),
                              nearHeight: 0.48, nearGroundRow: 790, nearX0: -0.30, nearSpeed: 0.24)
        case .tahoe:
            // the far shore from Mount Rose round to Heavenly and Mount Tallac; Fannette Island in
            // Emerald Bay passes once, its stone Tea House kept clear; Tahoe City's lakefront path
            var bay = PaintedBay(prefix: "tahoe", farW: 2962, farH: 286, farWater: 268, rowsPerScreen: 1560,
                                 seaDrop: 12, lmHeight: 0.40, lmWater: 780, lmStart: 0.20, lmSpan: 0.62,
                                 sacredPx: CGRect(x: 230, y: 280, width: 1020, height: 490),
                                 nearHeight: 0.56, nearGroundRow: 915, nearX0: -0.30, nearSpeed: 0.24)
            bay.lmBaseY = 0.875
            bay.nearToBottom = true
            bay.groundLine = 0.94
            return bay
        case .stPete:
            // after sunset across Tampa Bay: the Dali and the Mahaffey, downtown and the Vinoy; the St.
            // Pete Pier passes once, its building kept clear; Demens Landing's lawn, palms at the left
            var bay = PaintedBay(prefix: "stpete", farW: 3072, farH: 454, farWater: 436, rowsPerScreen: 2000,
                                 seaDrop: 4, lmHeight: 0.38, lmWater: 750, lmStart: 0.20, lmSpan: 0.62,
                                 sacredPx: CGRect(x: 160, y: 100, width: 1050, height: 520),
                                 nearHeight: 0.56, nearGroundRow: 830, nearX0: -0.20, nearSpeed: 0.24)
            bay.lmBaseY = 0.86
            bay.nearToBottom = true
            bay.groundLine = 0.89
            bay.farSacredPx = CGRect(x: 230, y: 240, width: 330, height: 180)   // the Dali
            return bay
        case .bigSur:
            // flying south: Pebble Beach and the golf links, Carmel Beach with its houses and steps,
            // the green ridges, then Bixby Bridge at the finish; the coast is one strip in 4 pieces,
            // with no passing landmark; the lift-off point with its cypress
            var bay = PaintedBay(prefix: "bigsur", farW: 6978, farH: 657, farWater: 655, rowsPerScreen: 1560,
                                 seaDrop: 0, lmHeight: 0.01, lmWater: 0, lmStart: 2, lmSpan: 1,
                                 sacredPx: .zero,
                                 nearHeight: 0.56, nearGroundRow: 790, nearX0: -0.12, nearSpeed: 0.24)
            bay.nearToBottom = true
            bay.groundLine = 0.87
            bay.farTiles = 4
            bay.farEndPx = 4850
            bay.farSacredPx = CGRect(x: 4560, y: 249, width: 600, height: 240)   // the bridge's arch and deck
            return bay
        default: return nil
        }
    }

    static let horizon = 0.77

    func landmarkFrame(w: Double, h: Double, progress p: Double) -> CGRect {
        let k = lmHeight * h / 1024
        let lw = 1536 * k, lh = 1024 * k
        let u = min(1, max(0, (p - lmStart) / lmSpan))
        let x0 = w * 1.15 - u * (w * 1.15 + lw + 20)
        let x = flowsRight ? w - x0 - lw : x0
        return CGRect(x: x, y: lmBaseY * h - lmWater * k, width: lw, height: lh)
    }

    /// the far strip's left edge and top on screen
    func farOrigin(w: Double, h: Double, scroll s: Double, progress p: Double) -> (x: Double, y: Double, k: Double) {
        let k = h / rowsPerScreen
        var room = max(0, farW * k - w)
        if let e = farEndPx { room = min(room, max(0, e * k - w / 2)) }
        let ox = room * farTravel(s, p)
        let top = farToBottom ? h - farH * k : PaintedBay.horizon * h - farWater * k
        return (flowsRight ? -(room - ox) : -ox, top, k)
    }

    func farSacred(w: Double, h: Double, scroll s: Double, progress p: Double) -> CGRect? {
        guard let px = farSacredPx else { return nil }
        let o = farOrigin(w: w, h: h, scroll: s, progress: p)
        let r = CGRect(x: o.x + Double(px.minX) * o.k, y: o.y + Double(px.minY) * o.k, width: Double(px.width) * o.k, height: Double(px.height) * o.k)
        return Double(r.maxX) > 0 && Double(r.minX) < w ? r : nil
    }

    func sacred(w: Double, h: Double, progress p: Double) -> CGRect? {
        let f = landmarkFrame(w: w, h: h, progress: p)
        let k = Double(f.height) / 1024
        let r = CGRect(x: Double(f.minX) + Double(sacredPx.minX) * k, y: Double(f.minY) + Double(sacredPx.minY) * k,
                       width: Double(sacredPx.width) * k, height: Double(sacredPx.height) * k)
        return Double(r.maxX) > 0 && Double(r.minX) < w ? r : nil
    }

    func draw(_ ctx: inout GraphicsContext, w: Double, h: Double, s: Double, progress p: Double,
              behindLandmark: (inout GraphicsContext) -> Void = { _ in }) {
        let fo = farOrigin(w: w, h: h, scroll: s, progress: p)
        let hz = farToBottom ? fo.y + farWater * fo.k : PaintedBay.horizon * h
        if let sky = PlaceArt.image(prefix + "_sky") {
            let areaH = hz + 0.02 * h
            let tr = farTravel(s, p)
            let r = PlaceArt.sky(&ctx, sky, w: w, bottom: areaH, travel: flowsRight ? 1 - tr : tr)
            if farToBottom {
                // the land's top edge dips below the horizon in places (around Mount Erciyes), so the
                // sky carries on a little further down: its own lowest rows, mirrored, so it runs on
                // seamlessly while the clouds stay where they are
                var g = ctx
                g.clip(to: Path(CGRect(x: 0, y: areaH - 1, width: w, height: 0.06 * h)))
                g.translateBy(x: 0, y: 2 * areaH)
                g.scaleBy(x: 1, y: -1)
                g.draw(Image(uiImage: sky), in: r)
            }
        }
        let k = fo.k
        let stripW = farW * k
        if farTiles > 0 {
            // only the pieces on screen are drawn
            let top = hz + seaDrop * k
            for i in 0..<farTiles {
                let x = fo.x + Double(i) * tilePx * k
                guard x < w, x + (tilePx + 2) * k > 0 else { continue }
                if !farToBottom, let sea = PlaceArt.image(prefix + "_sea_\(i + 1)") {
                    ctx.draw(Image(uiImage: sea), in: CGRect(x: x, y: top, width: Double(sea.size.width) * k, height: h - top + 2))
                }
            }
            for i in 0..<farTiles {
                let x = fo.x + Double(i) * tilePx * k
                guard x < w, x + (tilePx + 2) * k > 0, let far = PlaceArt.image(prefix + "_far_\(i + 1)") else { continue }
                ctx.draw(Image(uiImage: far), in: CGRect(x: x, y: fo.y, width: Double(far.size.width) * k, height: farH * k))
            }
        } else {
            if !farToBottom, let sea = PlaceArt.image(prefix + "_sea") {
                let top = hz + seaDrop * k
                ctx.draw(Image(uiImage: sea), in: CGRect(x: fo.x, y: top, width: stripW, height: h - top + 2))
            }
            if let far = PlaceArt.image(prefix + "_far") {
                ctx.draw(Image(uiImage: far), in: CGRect(x: fo.x, y: fo.y, width: stripW, height: farH * k + (farToBottom ? 1 : 0)))
            }
        }
        behindLandmark(&ctx)
        let lm = landmarkFrame(w: w, h: h, progress: p)
        if Double(lm.maxX) > 0 && Double(lm.minX) < w, let img = PlaceArt.image(prefix + "_landmark") {
            ctx.draw(Image(uiImage: img), in: lm)
        }
        if let near = PlaceArt.image(prefix + "_near") {
            let nh = nearHeight * h, nw = nh * 1.5
            let x0 = nearX0 * w - s * nearSpeed * w
            let x = flowsRight ? w - x0 - nw : x0
            let top = nearToBottom ? h - nh : (Place.ground + 0.02) * h - nh * nearGroundRow / 1024
            if x + nw > 0 { ctx.draw(Image(uiImage: near), in: CGRect(x: x, y: top, width: nw, height: nh)) }
        }
    }
}


extension PaintedBay {
    private static var farBalloons: [Int: UIImage] = [:]

    /// A small balloon for the far sky: a round envelope shaded from the upper right, its gores in
    /// two colours, the mouth in shade, and a wicker basket below. Made once for each colour.
    static func farBalloon(_ i: Int, _ c: (Double, Double, Double)) -> UIImage {
        if let im = farBalloons[i] { return im }
        let W: CGFloat = 96, H: CGFloat = 136
        let im = UIGraphicsImageRenderer(size: CGSize(width: W, height: H)).image { r in
            let g = r.cgContext
            let env = UIBezierPath()
            env.move(to: CGPoint(x: W * 0.5, y: 2))
            env.addCurve(to: CGPoint(x: W - 2, y: W * 0.48), controlPoint1: CGPoint(x: W * 0.80, y: 2), controlPoint2: CGPoint(x: W - 2, y: W * 0.20))
            env.addCurve(to: CGPoint(x: W * 0.62, y: W * 1.02), controlPoint1: CGPoint(x: W - 2, y: W * 0.74), controlPoint2: CGPoint(x: W * 0.72, y: W * 0.90))
            env.addLine(to: CGPoint(x: W * 0.38, y: W * 1.02))
            env.addCurve(to: CGPoint(x: 2, y: W * 0.48), controlPoint1: CGPoint(x: W * 0.28, y: W * 0.90), controlPoint2: CGPoint(x: 2, y: W * 0.74))
            env.addCurve(to: CGPoint(x: W * 0.5, y: 2), controlPoint1: CGPoint(x: 2, y: W * 0.20), controlPoint2: CGPoint(x: W * 0.20, y: 2))
            env.close()
            g.saveGState()
            env.addClip()
            let base = UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
            let alt = UIColor(red: min(1, c.0 * 0.55 + 0.42), green: min(1, c.1 * 0.55 + 0.40), blue: min(1, c.2 * 0.55 + 0.32), alpha: 1)
            // gores: vertical bands that narrow toward the edges, as on a round envelope
            let n = 8
            for k in 0..<n {
                let a0 = -Double.pi / 2 + Double(k) / Double(n) * Double.pi
                let a1 = -Double.pi / 2 + Double(k + 1) / Double(n) * Double.pi
                let x0 = W * 0.5 + CGFloat(sin(a0)) * W * 0.5, x1 = W * 0.5 + CGFloat(sin(a1)) * W * 0.5
                g.setFillColor((k % 2 == 0 ? base : alt).cgColor)
                g.fill(CGRect(x: x0, y: 0, width: x1 - x0 + 0.5, height: H))
            }
            // light from the upper right, shade to the lower left and under the crown's curve
            let space = CGColorSpaceCreateDeviceRGB()
            let lit = CGGradient(colorsSpace: space, colors: [UIColor(white: 1, alpha: 0.42).cgColor, UIColor(white: 1, alpha: 0).cgColor] as CFArray, locations: [0, 1])!
            g.drawRadialGradient(lit, startCenter: CGPoint(x: W * 0.66, y: W * 0.30), startRadius: 0, endCenter: CGPoint(x: W * 0.66, y: W * 0.30), endRadius: W * 0.55, options: [])
            let shade = CGGradient(colorsSpace: space, colors: [UIColor(white: 0, alpha: 0).cgColor, UIColor(red: 0.05, green: 0.05, blue: 0.12, alpha: 0.55).cgColor] as CFArray, locations: [0.45, 1])!
            g.drawRadialGradient(shade, startCenter: CGPoint(x: W * 0.62, y: W * 0.36), startRadius: 0, endCenter: CGPoint(x: W * 0.62, y: W * 0.36), endRadius: W * 0.78, options: [.drawsAfterEndLocation])
            g.restoreGState()
            // ropes and a wicker basket
            g.setStrokeColor(UIColor(white: 0.2, alpha: 0.6).cgColor)
            g.setLineWidth(1.2)
            g.move(to: CGPoint(x: W * 0.40, y: W * 1.02)); g.addLine(to: CGPoint(x: W * 0.44, y: W * 1.20))
            g.move(to: CGPoint(x: W * 0.60, y: W * 1.02)); g.addLine(to: CGPoint(x: W * 0.56, y: W * 1.20))
            g.strokePath()
            g.setFillColor(UIColor(red: 0.42, green: 0.28, blue: 0.15, alpha: 1).cgColor)
            g.fill(CGRect(x: W * 0.42, y: W * 1.20, width: W * 0.16, height: W * 0.14))
            g.setFillColor(UIColor(red: 0.62, green: 0.44, blue: 0.24, alpha: 1).cgColor)
            g.fill(CGRect(x: W * 0.42, y: W * 1.20, width: W * 0.08, height: W * 0.14))
        }
        farBalloons[i] = im
        return im
    }
}
