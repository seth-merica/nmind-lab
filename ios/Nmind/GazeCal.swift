import Foundation

/// A one-time eye calibration, saved on the phone so it is done once, not every session.
///
/// The Face ID camera's gaze reading has two faults that differ from person to person. It moves too
/// little or too much for a given look (the gains), and the shape of the eyelids bends it: opening the
/// eyes wide, squinting, or lids that relax as you calm down all shift where it thinks you look,
/// mostly up and down. The calibration measures both: a dot visits the middle and four corners, then
/// asks for wide eyes and a squint while you keep looking at the middle. Nothing leaves the phone.
struct GazeCal: Codable, Equatable {
    /// metres the gaze hit moves on the camera's x (screen down) for each metre the target moves down
    var gDown: Double
    /// metres the gaze hit moves on the camera's y (screen right) for each metre the target moves right
    var gRight: Double
    /// how far the lids bend the reading, in radians per unit of lid shape (times eye distance = metres)
    var kDown: Double
    var kRight: Double
    /// the lid shape when looking at the middle with relaxed eyes
    var lidRef: Double
    /// fit error, metres
    var rms: Double
    var date: Date

    private static let key = "nmind.gazecal.v1"

    static func load() -> GazeCal? {
        guard let d = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(GazeCal.self, from: d)
    }

    func save() {
        if let d = try? JSONEncoder().encode(self) { UserDefaults.standard.set(d, forKey: GazeCal.key) }
    }

    static func clear() { UserDefaults.standard.removeObject(forKey: key) }
}

/// Kept when a calibration ran but couldn't fit, so the next level doesn't ask again. The app
/// then learns your eyes as you go, and you can redo the calibration from the start screen.
enum CalibFlag {
    private static let key = "nmind.gazecal.tried.v1"
    static var tried: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }
}

/// What the calibration screen shows. The dot's place comes from `CalibPlan.dot`, by the clock,
/// so it glides at the screen's own frame rate.
struct CalibDot: Equatable {
    var start: Date?
    var text = "Look at the dot"
    var note = ""
}

/// The calibration: one smooth glide, measured all the way.
///
/// The old way stopped the dot at five places and threw away the second or so the eyes need to
/// land at each one. Now the dot rests on the middle for 0.7 s, then glides once round the screen
/// through the four corners and back, in about five seconds, easing round each corner. Your eyes
/// follow it, and every reading along the way is used, about 300 of them, where the old way kept
/// one number per stop. The fit pairs each reading with where the dot was a moment before, and
/// tries delays from 0 to 0.3 s to find how far your eyes and the camera trail the dot. A short
/// squint on the middle at the end measures how much the eyelids bend the reading. It solves for
/// the eye gains and the eyelid bend together, drops the worst stray readings (blinks, a glance
/// away) and fits once more. About seven seconds in all, once per person. Tested on simulated
/// readings: it recovers the gains, the delay and the lid bend to within a few percent.
enum CalibPlan {
    static let settle = 0.7
    static let glide = 5.0
    /// back on the middle at the end, a short squint shows how much your eyelids bend the reading
    static let squint = 1.2
    static var total: Double { settle + glide + squint + 0.25 }
    static let points: [(x: Double, y: Double)] = [(0.5, Engine.homeY), (0.14, 0.12), (0.86, 0.12),
                                                    (0.86, 0.88), (0.14, 0.88), (0.5, Engine.homeY)]
    /// screen proportions (width, height), for even speed along the path
    private static let aspect = (w: 0.46, h: 1.0)
    private static let lengths: [Double] = (0..<(points.count - 1)).map { i in
        hypot((points[i + 1].x - points[i].x) * aspect.w, (points[i + 1].y - points[i].y) * aspect.h)
    }

    /// Where the dot is, as a fraction of the screen, at `t` seconds from the start.
    static func dot(_ t: Double) -> (x: Double, y: Double) {
        guard t > settle else { return points[0] }
        let total = lengths.reduce(0, +)
        var u = min(1, (t - settle) / glide) * total
        for i in 0..<lengths.count {
            if u <= lengths[i] || i == lengths.count - 1 {
                let f = lengths[i] > 0 ? min(1, u / lengths[i]) : 1
                let e = 0.5 - 0.5 * cos(Double.pi * f)      // eases round each corner
                return (points[i].x + (points[i + 1].x - points[i].x) * e, points[i].y + (points[i + 1].y - points[i].y) * e)
            }
            u -= lengths[i]
        }
        return points[points.count - 1]
    }

    struct Sample { let t: Double, hx: Double, hy: Double, lid: Double, dist: Double }

    /// Median of a list (the middle value), robust to a stray frame or a half blink.
    static func median(_ v: [Double]) -> Double {
        guard !v.isEmpty else { return 0 }
        let s = v.sorted()
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }

    /// One axis: hit = g * offset + k * lidTerm + c, with a ridge that pulls k toward no bend when
    /// the lids barely changed independently of where you looked.
    private static func axis(_ o: [Double], _ q: [Double], _ hit: [Double]) -> (g: Double, k: Double, c: Double, res: [Double]) {
        let n = Double(o.count)
        let mo = o.reduce(0, +) / n, mq = q.reduce(0, +) / n, mh = hit.reduce(0, +) / n
        var soo = 0.0, soq = 0.0, sqq = 0.0, soh = 0.0, sqh = 0.0
        for i in 0..<o.count {
            let a = o[i] - mo, b = q[i] - mq, h = hit[i] - mh
            soo += a * a; soq += a * b; sqq += b * b; soh += a * h; sqh += b * h
        }
        let lam = 0.0004 * n / 3
        let det = soo * (sqq + lam) - soq * soq
        var g = 0.0, k = 0.0
        if abs(det) > 1e-12 {
            g = ((sqq + lam) * soh - soq * sqh) / det
            k = (soo * sqh - soq * soh) / det
        }
        k = max(-0.6, min(0.6, k))
        let c = mh - g * mo - k * mq
        let res = (0..<o.count).map { hit[$0] - (g * o[$0] + k * q[$0] + c) }
        return (g, k, c, res)
    }

    /// Fits the calibration from the glide's readings. `screen` is the screen size in metres.
    static func fit(_ samples: [Sample], screen: (w: Double, h: Double)) -> GazeCal? {
        guard samples.count >= 90 else { return nil }
        let resting = samples.filter { $0.t > 0.25 && $0.t < settle }
        let lidRef = median((resting.isEmpty ? samples : resting).map { $0.lid })

        func solve(_ use: [Sample], lag: Double) -> (down: (g: Double, k: Double, c: Double, res: [Double]),
                                                     right: (g: Double, k: Double, c: Double, res: [Double]), rms: Double, kept: [Sample])? {
            let s = use.filter { $0.t - lag > 0.25 }
            guard s.count >= 80 else { return nil }
            var ox: [Double] = [], oy: [Double] = [], q: [Double] = []
            for e in s {
                let d = dot(e.t - lag)
                ox.append((d.x - 0.5) * screen.w); oy.append((d.y - Engine.homeY) * screen.h)
                q.append(e.dist * (e.lid - lidRef))
            }
            let down = axis(oy, q, s.map { $0.hx })
            let right = axis(ox, q, s.map { $0.hy })
            let all = down.res + right.res
            let rms = (all.map { $0 * $0 }.reduce(0, +) / Double(all.count)).squareRoot()
            return (down, right, rms, s)
        }

        // the delay that lines the readings up best
        var best: (lag: Double, rms: Double) = (0, .greatestFiniteMagnitude)
        var lag = 0.0
        while lag <= 0.3 {
            if let f = solve(samples, lag: lag), f.rms < best.rms { best = (lag, f.rms) }
            lag += 1.0 / 60
        }
        guard let first = solve(samples, lag: best.lag) else { return nil }
        // drop stray readings (a blink, a glance away) and fit again
        let err = (0..<first.kept.count).map { hypot(first.down.res[$0], first.right.res[$0]) }
        let cut = max(0.004, 3 * 1.4826 * median(err))
        let clean = (0..<first.kept.count).filter { err[$0] <= cut }.map { first.kept[$0] }
        guard let f = solve(clean, lag: best.lag) else { return nil }
        let ok = (0.3...4.0).contains(abs(f.down.g)) && (0.3...4.0).contains(abs(f.right.g)) && f.rms < 0.05
        guard ok else { return nil }
        return GazeCal(gDown: f.down.g, gRight: f.right.g, kDown: f.down.k, kRight: f.right.k,
                       lidRef: lidRef, rms: f.rms, date: Date())
    }
}
