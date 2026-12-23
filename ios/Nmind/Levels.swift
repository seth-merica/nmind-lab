import Foundation

// Levels: 24 of them, in five chapters, across the three ways to play.
//
// How a level is won (from the level research, Dec 22): the ring around the centre fills while you
// are in the green, meaning focus and calm are both high. Green fills it at full rate, orange at
// about a third, red not at all, and it never drains, so a slip costs time, never progress. Fill
// the ring and the level is won. There is no fail state and no visible countdown. If a level runs
// well past its expected length, the fill quietly gets more forgiving.
//
// Stars: one for finishing; two for a long unbroken stretch in the green; three for spending most
// of the level in the green, or, on levels with lanterns, gates or lights, for gathering them all.
// Balloon levels count green time while you fly; Heart levels are won by bursting hearts.

struct Level: Identifiable, Equatable {
    let n: Int
    let chapter: Int
    let name: String
    let mode: PlayMode
    /// about how long it takes, in minutes, shown on the card
    let minutes: Double
    /// seconds of green to fill the ring (Tunnel and Balloon)
    let fill: Double
    /// longest unbroken green stretch for the second star, seconds
    let hold: Double
    /// share of the level in the green for the third star
    let share: Double
    /// what's new in this level, one line
    let intro: String
    var lanterns = 0
    var gates = 0
    var orbs = 0
    var wind = false
    /// Heart levels: how many hearts to burst, and about how many seconds of deep focus each takes
    var bursts = 0
    var heartSeconds = 0.0
    /// the centre wanders further (1 is normal)
    var wander = 1.0
    /// the ring's progress stays hidden until the end
    var hidden = false
    /// which world of the void the level opens in
    var world = 0
    /// Balloon levels: where in the world you fly, how many obstacles come, and whether touching
    /// one pops the balloon (later levels) or only bumps it (earlier ones)
    var place: Place? = nil
    var obstacles = 0
    var pops = false

    var id: Int { n }
    var collectibles: Int { lanterns + gates + orbs }
    static func == (a: Level, b: Level) -> Bool { a.n == b.n }

    /// The third star's ask, in words.
    var threeStar: String {
        let base = threeStarBase
        return pops ? base + " with no pops" : base
    }

    private var threeStarBase: String {
        if collectibles > 0 {
            if lanterns > 0 && gates > 0 { return "every lantern and gate" }
            if lanterns > 0 { return "all \(lanterns) lanterns" }
            if gates > 0 { return "all \(gates) gates" }
            return "all \(orbs) lights"
        }
        return "\(Int((share * 100).rounded()))% in the green"
    }

    var goal: String {
        if mode == .heart { return bursts == 1 ? "Burst the heart" : "Burst \(bursts) hearts" }
        return "Fill the ring"
    }
}

enum Levels {
    static let chapters = ["First Light", "Skyward", "Heartbeat", "Deeper", "The Void"]

    static let all: [Level] = [
        Level(n: 1, chapter: 0, name: "First Light", mode: .tunnel, minutes: 1, fill: 40, hold: 10, share: 0.65,
              intro: "Rest your eyes on the center. While the ring glows green, it fills."),
        Level(n: 2, chapter: 0, name: "Soft Gaze", mode: .tunnel, minutes: 1.25, fill: 50, hold: 15, share: 0.7,
              intro: "Soften your face. A loose jaw and a smooth brow count as much as steady eyes.", world: 1),
        Level(n: 3, chapter: 0, name: "Return", mode: .tunnel, minutes: 1.5, fill: 60, hold: 15, share: 0.7,
              intro: "Drifting is fine. Every time you come back to green, a spark lights.", world: 2),
        Level(n: 4, chapter: 0, name: "The Long Glide", mode: .tunnel, minutes: 2, fill: 85, hold: 25, share: 0.75,
              intro: "Stay mellow and the void pulls you into a dive.", world: 3),

        Level(n: 5, chapter: 1, name: "Ground Crew", mode: .balloon, minutes: 1.25, fill: 45, hold: 15, share: 0.75,
              intro: "Over the cliffs of Big Sur. Your focus heats the burner, and deeper focus lifts the balloon off the ground.",
              place: .bigSur),
        Level(n: 6, chapter: 1, name: "Lift-Off", mode: .balloon, minutes: 1.5, fill: 60, hold: 20, share: 0.75,
              intro: "St. Petersburg and the Sunshine Skyway. Once you're up, the balloon goes where you look. Steer around the birds; a bump only nudges it.",
              place: .stPete, obstacles: 4),
        Level(n: 7, chapter: 1, name: "Drift", mode: .balloon, minutes: 2, fill: 80, hold: 25, share: 0.75,
              intro: "Koh Samui. Lanterns float ahead; look at one to fly to it, and ease around the kites.", lanterns: 8,
              place: .kohSamui, obstacles: 5),
        Level(n: 8, chapter: 1, name: "Sea Breeze", mode: .balloon, minutes: 2.5, fill: 100, hold: 30, share: 0.75,
              intro: "Rio, past Sugarloaf. Fly through the gates. Tension stirs the wind, so stay soft.", gates: 6, wind: true,
              place: .rio, obstacles: 6),
        Level(n: 9, chapter: 1, name: "Golden Hour", mode: .balloon, minutes: 3, fill: 120, hold: 40, share: 0.8,
              intro: "Sunset over Manila Bay. From here on, touching a kite or a bird pops the balloon, so steer clear.", lanterns: 10,
              place: .manila, obstacles: 6, pops: true),

        Level(n: 10, chapter: 2, name: "Ember", mode: .heart, minutes: 1.5, fill: 0, hold: 20, share: 0.75,
              intro: "Deeper focus grows the heart. Hold it deep until it fills the ring and bursts.", bursts: 1, heartSeconds: 30),
        Level(n: 11, chapter: 2, name: "Pulse", mode: .heart, minutes: 2, fill: 0, hold: 25, share: 0.8,
              intro: "The heart beats with yours. Two to burst.", bursts: 2, heartSeconds: 30),
        Level(n: 12, chapter: 2, name: "Bloom", mode: .heart, minutes: 2.5, fill: 0, hold: 30, share: 0.8,
              intro: "Three hearts, each a little fuller before it goes.", bursts: 3, heartSeconds: 34),
        Level(n: 13, chapter: 2, name: "Open Heart", mode: .heart, minutes: 3.5, fill: 0, hold: 45, share: 0.8,
              intro: "Four hearts. The last one opens into the void.", bursts: 4, heartSeconds: 40),

        Level(n: 14, chapter: 3, name: "Steer", mode: .tunnel, minutes: 2.5, fill: 100, hold: 30, share: 0.8,
              intro: "Your eyes steer the tunnel. Look at each light as it comes and gather it.", orbs: 6, world: 4),
        Level(n: 15, chapter: 3, name: "Spiral", mode: .tunnel, minutes: 3, fill: 120, hold: 40, share: 0.8,
              intro: "The center wanders further. Follow it softly.", wander: 1.6, world: 5),
        Level(n: 16, chapter: 3, name: "Prism", mode: .tunnel, minutes: 3.5, fill: 150, hold: 45, share: 0.8,
              intro: "A world of rare color. Dives come one after another.", world: 7),
        Level(n: 17, chapter: 3, name: "Still Water", mode: .tunnel, minutes: 4, fill: 180, hold: 60, share: 0.85,
              intro: "The ring keeps its progress to itself. Trust the stillness.", hidden: true, world: 6),
        Level(n: 18, chapter: 3, name: "Night Flight", mode: .balloon, minutes: 4, fill: 180, hold: 60, share: 0.8,
              intro: "Cappadocia before dawn, among the fairy chimneys. Lanterns glow brightest when you are calm.", lanterns: 10,
              place: .cappadocia, obstacles: 8, pops: true),

        Level(n: 19, chapter: 4, name: "Twin Flame", mode: .heart, minutes: 4.5, fill: 0, hold: 60, share: 0.85,
              intro: "Five hearts, and each burst makes the void brighter.", bursts: 5, heartSeconds: 42),
        Level(n: 20, chapter: 4, name: "Horizon", mode: .balloon, minutes: 5, fill: 240, hold: 75, share: 0.85,
              intro: "The Grand Canyon, with every balloon skill at once: lanterns, gates, wind and rock spires.", lanterns: 8, gates: 6, wind: true,
              place: .grandCanyon, obstacles: 10, pops: true),
        Level(n: 21, chapter: 4, name: "Deep Field", mode: .tunnel, minutes: 5, fill: 240, hold: 75, share: 0.85,
              intro: "The longest dive yet, with lights to gather in the deep.", orbs: 8, world: 8),
        Level(n: 22, chapter: 4, name: "Heart of Light", mode: .heart, minutes: 6, fill: 0, hold: 90, share: 0.85,
              intro: "Six hearts, slower to fill, brighter when they burst.", bursts: 6, heartSeconds: 48),
        Level(n: 23, chapter: 4, name: "Quiet Mind", mode: .tunnel, minutes: 7, fill: 330, hold: 120, share: 0.85,
              intro: "No progress shown. Only the stillness, until it's done.", hidden: true, world: 9),
        Level(n: 24, chapter: 4, name: "The Void", mode: .tunnel, minutes: 8, fill: 400, hold: 150, share: 0.9,
              intro: "The finale. All the way in.", wander: 1.3, world: 12),
    ]

    static func level(_ n: Int) -> Level? { all.first { $0.n == n } }
}

/// The play streak: days in a row with a level played. A level counts once you finish it or play
/// it for a minute with your face in view. It forgives: every 7 days of streak earns a rest day
/// (up to 2 saved), and a single missed day spends one instead of breaking the streak.
struct PlayStreak: Codable {
    var days = 0
    var best = 0
    var lastDay = ""
    var rests = 0
    var playedToday = 0
    var totalPlayed = 0

    static func day(_ offset: Int = 0) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date().addingTimeInterval(Double(offset) * 86_400))
    }

    /// The streak as it stands right now: still alive if you played today or yesterday, or the
    /// day before with a rest day saved.
    var current: Int {
        if lastDay == PlayStreak.day() || lastDay == PlayStreak.day(-1) { return days }
        if lastDay == PlayStreak.day(-2) && rests > 0 { return days }
        return 0
    }
    var playedTodayCount: Int { lastDay == PlayStreak.day() ? playedToday : 0 }
}

/// What a level played did to the streak, for the end-of-level card.
struct StreakNews {
    let days: Int
    let extended: Bool      // the first level today, so the streak grew
    let usedRest: Bool
    let earnedRest: Bool
    let today: Int
    let best: Bool
}

/// Stars and progress, kept on this phone.
final class LevelStore: ObservableObject {
    static let shared = LevelStore()
    private static let key = "nmind.levels.v1"
    private static let streakKey = "nmind.streak.v1"
    @Published private(set) var streak = PlayStreak()
    private static let devKey = "nmind.dev.v1"
    /// Developer mode, for testing: every level open, and a Finish button while you play.
    /// Stars and the streak still count as normal.
    @Published var devMode: Bool {
        didSet { UserDefaults.standard.set(devMode, forKey: LevelStore.devKey) }
    }

    struct Best: Codable { var stars = 0; var seconds = 0.0; var share = 0.0 }
    @Published private(set) var best: [Int: Best] = [:]
    /// the level shown on the start screen
    @Published var selected: Int

    private init() {
        if let d = UserDefaults.standard.data(forKey: LevelStore.key),
           let b = try? JSONDecoder().decode([Int: Best].self, from: d) {
            best = b
        }
        if let d = UserDefaults.standard.data(forKey: LevelStore.streakKey),
           let st = try? JSONDecoder().decode(PlayStreak.self, from: d) {
            streak = st
        }
        devMode = UserDefaults.standard.bool(forKey: LevelStore.devKey)
        selected = 1
        selected = nextUp
    }

    /// Counts a level played toward today and the streak.
    func countPlay() -> StreakNews {
        var st = streak
        let today = PlayStreak.day()
        var extended = false, usedRest = false, earnedRest = false
        if st.lastDay == today {
            st.playedToday += 1
        } else {
            if st.lastDay == PlayStreak.day(-1) {
                st.days += 1
            } else if st.lastDay == PlayStreak.day(-2) && st.rests > 0 {
                st.rests -= 1
                st.days += 1
                usedRest = true
            } else {
                st.days = 1
            }
            extended = true
            st.playedToday = 1
            st.lastDay = today
            if st.days % 7 == 0 && st.rests < 2 { st.rests += 1; earnedRest = true }
        }
        st.totalPlayed += 1
        let newBest = st.days > st.best && st.days > 1
        st.best = max(st.best, st.days)
        streak = st
        if let d = try? JSONEncoder().encode(st) { UserDefaults.standard.set(d, forKey: LevelStore.streakKey) }
        return StreakNews(days: st.days, extended: extended, usedRest: usedRest, earnedRest: earnedRest,
                          today: st.playedToday, best: newBest && extended)
    }

    func stars(_ n: Int) -> Int { best[n]?.stars ?? 0 }
    var totalStars: Int { best.values.reduce(0) { $0 + $1.stars } }
    func unlocked(_ n: Int) -> Bool { devMode || n == 1 || stars(n - 1) > 0 }
    /// the first level not yet finished, or the last one
    var nextUp: Int { Levels.all.first { stars($0.n) == 0 }?.n ?? Levels.all.count }

    /// Saves a finished level. Returns true if it beat the stars you had.
    @discardableResult
    func record(_ n: Int, stars: Int, seconds: Double, share: Double) -> Bool {
        var b = best[n] ?? Best()
        let better = stars > b.stars
        b.stars = max(b.stars, stars)
        b.seconds = b.seconds == 0 ? seconds : min(b.seconds, seconds)
        b.share = max(b.share, share)
        best[n] = b
        if let d = try? JSONEncoder().encode(best) { UserDefaults.standard.set(d, forKey: LevelStore.key) }
        return better
    }
}

/// One play of a level, from start to finish. Journey updates the fill four times a second;
/// the scene adds lanterns, gates, lights and bursts as they happen.
final class LevelRun {
    let level: Level
    private(set) var elapsed = 0.0          // seconds with your face in view
    private(set) var greenSeconds = 0.0
    private(set) var filled = 0.0           // seconds of fill
    private(set) var run = 0.0, bestRun = 0.0
    private(set) var returns = 0
    private var wasGreen = false, everGreen = false
    var collected = 0
    var missed = 0
    var bursts = 0
    /// balloons popped on obstacles, and whether the scene is between balloons (no fill then)
    var pops = 0
    var paused = false
    /// set when the level is won; the scene plays the finish, then the session ends
    var wonAt: Double?
    /// the zone right now: 2 green, 1 orange, 0 red
    private(set) var zone = 0

    init(_ level: Level) { self.level = level }

    /// Green, orange and red, from focus (which already folds in calm) with a little help from mellow calm.
    static func zone(F: Double, mellow: Bool) -> Int {
        let f = F + (mellow ? 0.04 : 0)
        if f >= 0.72 { return 2 }
        if f >= 0.52 { return 1 }
        return 0
    }

    /// 0 to 1: how far the level is
    var progress: Double {
        if level.mode == .heart { return min(1, Double(bursts) / Double(max(1, level.bursts))) }
        return min(1, filled / max(1, level.fill))
    }

    var won: Bool { wonAt != nil }

    func update(dt: Double, F: Double, reading: Bool, mellow: Bool) {
        guard reading, !won, !paused else { run = 0; return }
        elapsed += dt
        zone = LevelRun.zone(F: F, mellow: mellow)
        // a level running well past its expected length gets gently easier
        let expected = level.minutes * 60
        let assist = max(0, min(1, (elapsed - 1.5 * expected) / expected))
        let rate: Double
        switch zone {
        case 2: rate = 1
        case 1: rate = 0.35 + 0.4 * assist
        default: rate = 0.1 * assist
        }
        filled += rate * dt
        if zone == 2 {
            greenSeconds += dt
            run += dt
            bestRun = max(bestRun, run)
            if !wasGreen && everGreen { returns += 1 }
            everGreen = true
        } else if zone == 0 {
            run = 0
        }
        // orange keeps a green stretch going but doesn't add to it
        wasGreen = zone == 2 ? true : (zone == 0 ? false : wasGreen)
    }

    /// Developer mode: fill the ring (or burst the hearts) now.
    func finishNow() {
        filled = max(filled, level.fill)
        bursts = max(bursts, level.bursts)
    }

    /// The level's goal is met.
    var goalMet: Bool {
        if level.mode == .heart { return bursts >= level.bursts }
        return filled >= level.fill
    }

    var share: Double { elapsed > 0 ? greenSeconds / elapsed : 0 }

    var stars: Int {
        guard won else { return 0 }
        var s = 1
        if bestRun >= level.hold { s += 1 }
        let third = (level.collectibles > 0 ? collected >= level.collectibles : share >= level.share) && (!level.pops || pops == 0)
        if third { s += 1 }
        return s
    }
}

/// What the end-of-level card shows.
struct LevelResult {
    let level: Level
    let won: Bool
    let stars: Int
    let improved: Bool
    let seconds: Double
    let share: Double
    let bestRun: Double
    let progress: Double
    let collected: Int
    let returns: Int
    var pops = 0
    var streak: StreakNews? = nil
}
