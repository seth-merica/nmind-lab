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
    /// a stable name, so saved stars survive renumbering
    var key = ""
    /// the game this level plays: every level in a theme plays as its own game
    var game: Game = .plain

    var id: Int { n }
    var collectibles: Int { lanterns + gates + orbs }
    static func == (a: Level, b: Level) -> Bool { a.n == b.n }

    /// The third star's ask, in words.
    var threeStar: String {
        let base = threeStarBase
        return pops ? base + " with no pops" : base
    }

    private var threeStarBase: String {
        if game == .follow { return "stay with the lead balloon \(Int((share * 100).rounded()))% of the flight" }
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
        switch game {
        case .constellation: return "Light all 8 stars"
        case .rise: return "Fill all eight centers"
        case .climb: return "Light the whole column"
        case .call: return "Steady all eight centers"
        case .blossom: return "Open 10 blossoms"
        default: return "Fill the ring"
        }
    }
    /// games whose progress the scene works out itself (it can fall back), not the ring's fill
    /// What you achieved, said on the finish and the result card: the game's own goal, reached.
    var finish: String {
        switch game {
        case .plain: return "The light is steady"
        case .soften: return "The frost has melted"
        case .returns: return "Every return gathered"
        case .glide: return "The long glide is complete"
        case .flight: return "Carried down the Big Sur coast"
        case .gates: return "Across the bay at St. Pete"
        case .lanterns: return "Every lantern lit"
        case .wind: return "The breeze has settled"
        case .follow: return "Side by side over Manila Bay"
        case .night: return "The sun is up over Cappadocia"
        case .horizon: return "Across Lake Tahoe"
        case .ember: return "The heart center is lit"
        case .waves: return "Eight beats, one heart"
        case .petals: return "The lotus is open"
        case .gather: return "Warmth to every edge"
        case .twin: return "The two flames are one"
        case .breathe: return "The heart is full of light"
        case .orbs: return "Every light gathered"
        case .spiral: return "The spiral is still"
        case .prism: return "Pure light"
        case .still: return "Still water"
        case .constellation: return "The constellation is lit"
        case .rise: return "Light above the crown"
        case .climb: return "The whole column is lit"
        case .call: return "All eight centers in balance"
        case .seedling: return "The redwood burst into light"
        case .stillwind: return "The dragon blood tree is full"
        case .blossom: return "The cherry is in bloom"
        case .seasons: return "Autumn fire"
        case .roots: return "Light from root to crown"
        case .dive: return "Through the light"
        case .fade: return "A quiet mind"
        case .finale: return "All the way in"
        }
    }

    var sceneProgress: Bool { [.constellation, .climb, .call].contains(game) || mode == .tree }
}

/// What each level plays. Within a theme, each is its own game.
enum Game: String {
    // First Light, Deeper and The Void: the tunnel
    case plain, soften, returns, glide, orbs, spiral, prism, still, constellation, dive, fade, finale
    // Energy Centers
    case rise, climb, call
    // Skyward
    case flight, gates, lanterns, wind, follow, night, horizon
    // Heartbeat
    case ember, waves, petals, gather, twin, breathe
    // Grove
    case seedling, stillwind, blossom, seasons, roots

    /// the Grove's tree for this game
    var treeSpecies: TreeSpecies {
        switch self {
        case .seedling: return .redwood
        case .stillwind: return .dragon
        case .blossom: return .cherry
        case .seasons: return .maple
        case .roots: return .fig
        default: return .cherry
        }
    }
}

enum Levels {
    static let chapters = ["First Light", "Skyward", "Heartbeat", "Deeper", "Energy Centers", "Grove", "The Void"]

    static let all: [Level] = [
        // First Light: learning to rest on the center
        Level(n: 1, chapter: 0, name: "First Light", mode: .tunnel, minutes: 1, fill: 40, hold: 10, share: 0.65,
              intro: "Rest your eyes on the center. While the ring glows green, it fills.", key: "firstLight", game: .plain),
        Level(n: 2, chapter: 0, name: "Soft Gaze", mode: .tunnel, minutes: 1.25, fill: 50, hold: 15, share: 0.7,
              intro: "Frost has formed round the ring. A loose jaw and a smooth brow melt it, and soft focus fills faster.", world: 1,
              key: "softGaze", game: .soften),
        Level(n: 3, chapter: 0, name: "Return", mode: .tunnel, minutes: 1.5, fill: 60, hold: 15, share: 0.7,
              intro: "Drifting is fine. Every time you come back to green, a spark lights. Gather the returns.", world: 2,
              key: "return", game: .returns),
        Level(n: 4, chapter: 0, name: "The Long Glide", mode: .tunnel, minutes: 2, fill: 85, hold: 25, share: 0.75,
              intro: "Stay mellow and the void pulls you into a dive.", world: 3, key: "longGlide", game: .glide),

        // Skyward: the balloon, a different flight in each place
        Level(n: 5, chapter: 1, name: "Ground Crew", mode: .balloon, minutes: 1.5, fill: 50, hold: 15, share: 0.75,
              intro: "Big Sur. Rest your eyes on the burner. Calm focus heats it, lifts you off the lawn and carries you down the coast. When focus slips you sink gently.",
              place: .bigSur, key: "groundCrew", game: .flight),
        Level(n: 6, chapter: 1, name: "Bayfront", mode: .balloon, minutes: 2, fill: 70, hold: 20, share: 0.75,
              intro: "St. Petersburg after sunset. Breathe with the glow around the balloon, in as it widens and out as it softens, and let calm carry you past the Dali, downtown and the St. Pete Pier.",
              place: .stPete, key: "liftOff", game: .gates),
        Level(n: 7, chapter: 1, name: "Lantern Festival", mode: .balloon, minutes: 2, fill: 80, hold: 25, share: 0.75,
              intro: "Koh Samui, out past the Ang Thong islands and the Big Buddha. Lanterns float at the height calm carries you. Stay calm and you drift through each one and light it.", lanterns: 8,
              place: .kohSamui, key: "drift", game: .lanterns),
        Level(n: 8, chapter: 1, name: "Sea Breeze", mode: .balloon, minutes: 2.5, fill: 100, hold: 30, share: 0.75,
              intro: "Rio, from Ipanema past Sugarloaf and Christ the Redeemer. Tension stirs the sea breeze and rocks the balloon. Soften your face and shoulders and the air goes still.", wind: true,
              place: .rio, key: "seaBreeze", game: .wind),
        Level(n: 9, chapter: 1, name: "Bay at Dusk", mode: .balloon, minutes: 3, fill: 110, hold: 35, share: 0.6,
              intro: "Dusk over Manila Bay, from the Baywalk past the city towers to the old walled city. A lead balloon flies ahead. Calm focus carries you up beside it; when focus slips it pulls away.",
              place: .manila, key: "goldenHour", game: .follow),
        Level(n: 10, chapter: 1, name: "Before Sunrise", mode: .balloon, minutes: 3.5, fill: 130, hold: 45, share: 0.8,
              intro: "Cappadocia before sunrise, past Uchisar Castle and the fairy chimneys of Pasabag, with balloons lifting off all around you. Lanterns glow only as bright as you are calm.", lanterns: 10,
              place: .cappadocia, key: "nightFlight", game: .night),
        Level(n: 11, chapter: 1, name: "Horizon", mode: .balloon, minutes: 4, fill: 160, hold: 60, share: 0.85,
              intro: "Lake Tahoe on a clear winter morning, from the Tahoe City lakefront past Fannette Island, with Heavenly and Mount Tallac across the water. One long, calm flight across the lake, lighting lanterns as calm carries you.", lanterns: 6,
              place: .tahoe, key: "horizon", game: .horizon),

        // Heartbeat: the heart center, a different game each time
        Level(n: 12, chapter: 2, name: "Ember", mode: .heart, minutes: 1.5, fill: 0, hold: 20, share: 0.75,
              intro: "Deeper focus grows the heart center. Hold it deep until it fills the ring and bursts.", bursts: 1, heartSeconds: 30,
              key: "ember", game: .ember),
        Level(n: 13, chapter: 2, name: "Pulse", mode: .heart, minutes: 2, fill: 0, hold: 25, share: 0.8,
              intro: "The heart sends out a wave every few beats. Be in the green as a wave reaches the ring and it lights a bead. Eight beads burst it.",
              bursts: 2, heartSeconds: 30, key: "pulse", game: .waves),
        Level(n: 14, chapter: 2, name: "Bloom", mode: .heart, minutes: 2.5, fill: 0, hold: 30, share: 0.8,
              intro: "Eight petals wrap the heart. Hold steady and they open one at a time; a slip closes the one that's opening.",
              bursts: 2, heartSeconds: 34, key: "bloom", game: .petals),
        Level(n: 15, chapter: 2, name: "Open Heart", mode: .heart, minutes: 3, fill: 0, hold: 30, share: 0.8,
              intro: "Soften your gaze until it takes in the whole screen. Stay soft and calm and warmth spreads out from the heart, until it reaches every edge.",
              bursts: 2, heartSeconds: 36, key: "openHeart", game: .gather),
        Level(n: 16, chapter: 2, name: "Twin Flame", mode: .heart, minutes: 3.5, fill: 0, hold: 45, share: 0.85,
              intro: "Two flames, one cool and one warm, circle your heart. Hold the center without following either; deep focus draws them in, and when they meet they burst together.",
              bursts: 2, heartSeconds: 38, key: "twinFlame", game: .twin),
        Level(n: 17, chapter: 2, name: "Heart of Light", mode: .heart, minutes: 4.5, fill: 0, hold: 60, share: 0.85,
              intro: "Breathe with the heart: in as it opens, out as it softens. Steady breath and calm focus fill it with light.",
              bursts: 3, heartSeconds: 42, key: "heartOfLight", game: .breathe),

        // Deeper: the tunnel asks more of you
        Level(n: 18, chapter: 3, name: "Steer", mode: .tunnel, minutes: 2.5, fill: 100, hold: 30, share: 0.8,
              intro: "Your eyes steer the tunnel. Look at each light as it comes and gather it.", orbs: 6, world: 4,
              key: "steer", game: .orbs),
        Level(n: 19, chapter: 3, name: "Spiral", mode: .tunnel, minutes: 3, fill: 120, hold: 40, share: 0.8,
              intro: "The center wanders further. Follow it softly.", wander: 1.6, world: 5, key: "spiral", game: .spiral),
        Level(n: 20, chapter: 3, name: "Prism", mode: .tunnel, minutes: 3.5, fill: 150, hold: 45, share: 0.8,
              intro: "A world of rare color. Dives come one after another.", world: 7, key: "prism", game: .prism),
        Level(n: 21, chapter: 3, name: "Still Water", mode: .tunnel, minutes: 4, fill: 180, hold: 60, share: 0.85,
              intro: "The ring keeps its progress to itself. Trust the stillness.", hidden: true, world: 6, key: "stillWater", game: .still),
        Level(n: 22, chapter: 3, name: "Constellation", mode: .tunnel, minutes: 4, fill: 160, hold: 50, share: 0.8,
              intro: "Stars appear one at a time. Look at each and hold calm until it lights; together they draw a constellation.",
              world: 10, key: "constellation", game: .constellation),

        // Energy Centers: energy moves through the eight centers, from the base to above the head
        Level(n: 23, chapter: 4, name: "Rising", mode: .tunnel, minutes: 3, fill: 120, hold: 40, share: 0.8,
              intro: "Eight centers, from the base of the body to above the head. Breathe with the light: it rises from the base as you breathe in and settles as you breathe out. Calm focus fills each center, and the energy moves up to the next.",
              world: 11, key: "rising", game: .rise),
        Level(n: 24, chapter: 4, name: "Breath Wave", mode: .tunnel, minutes: 3.5, fill: 150, hold: 45, share: 0.8,
              intro: "All eight centers glow faintly at once. Rest your eyes at the heart and breathe with the light: each in-breath sends a wave up the whole spine, and every calm breath leaves the column brighter.",
              world: 11, key: "climb", game: .climb),
        Level(n: 25, chapter: 4, name: "Balance", mode: .tunnel, minutes: 4, fill: 150, hold: 45, share: 0.8,
              intro: "The centers waver, out of balance. One at a time calls you; rest your eyes on it and breathe with it until it steadies. When all eight are steady they join into one still column.",
              world: 11, key: "callAnswer", game: .call),

        // Grove: the tree you shaped on the start screen
        Level(n: 26, chapter: 5, name: "Seedling", mode: .tree, minutes: 2, fill: 70, hold: 20, share: 0.75,
              intro: "A Big Sur forest. Focus gathers light into the ground, and a coast redwood rises from it toward the light through the fog. Fully grown, deep focus releases it.",
              key: "seedling", game: .seedling),
        Level(n: 27, chapter: 5, name: "Still Wind", mode: .tree, minutes: 2.5, fill: 100, hold: 30, share: 0.8,
              intro: "Socotra's high plateau. Light gathers and a dragon blood tree grows, its crown filling in last. Wind blows when your focus slips or you tense; it only releases once the air is still.",
              key: "stillWind", game: .stillwind),
        Level(n: 28, chapter: 5, name: "First Blossoms", mode: .tree, minutes: 3, fill: 120, hold: 35, share: 0.8,
              intro: "A pond in Kyoto at dusk. Light gathers and a cherry grows, bare as cherries are before they bloom. Then buds glow one at a time; look at each until it opens, and full bloom releases its petals.",
              key: "firstBlossoms", game: .blossom),
        Level(n: 29, chapter: 5, name: "Four Seasons", mode: .tree, minutes: 4, fill: 160, hold: 50, share: 0.85,
              intro: "A Japanese maple in a garden. Light gathers and it grows through spring into summer red. Deep focus turns it to autumn fire, and its leaves fly free into the first snow.",
              key: "fourSeasons", game: .seasons),

        Level(n: 30, chapter: 5, name: "Deep Roots", mode: .tree, minutes: 4, fill: 170, hold: 55, share: 0.85,
              intro: "A Sydney harbour park. Light gathers and a Moreton Bay fig grows, its great roots spreading as you stay steady and sending light up into the crown.",
              key: "deepRoots", game: .roots),

        // The Void
        Level(n: 31, chapter: 6, name: "Deep Field", mode: .tunnel, minutes: 5, fill: 240, hold: 75, share: 0.85,
              intro: "Let go and fall. Each moment of calm focus carries you deeper, past stars and clouds of light, toward the light far below.", world: 8,
              key: "deepField", game: .dive),
        Level(n: 32, chapter: 6, name: "Quiet Mind", mode: .tunnel, minutes: 6, fill: 300, hold: 120, share: 0.85,
              intro: "No ring, no numbers. As your mind quiets, the light dims to a single point. Rest there until it's done.", hidden: true, world: 9,
              key: "quietMind", game: .fade),
        Level(n: 33, chapter: 6, name: "The Void", mode: .tunnel, minutes: 8, fill: 400, hold: 150, share: 0.9,
              intro: "The finale. All the way in.", wander: 1.3, world: 12, key: "void", game: .finale),
    ]

    /// The keys of the 24 levels as they were numbered before 0.34, for carrying saved stars over.
    static let oldKeys = ["firstLight", "softGaze", "return", "longGlide", "groundCrew", "liftOff", "drift", "seaBreeze",
                          "goldenHour", "ember", "pulse", "bloom", "openHeart", "steer", "spiral", "prism", "stillWater",
                          "nightFlight", "twinFlame", "horizon", "deepField", "heartOfLight", "quietMind", "void"]

    static func level(_ n: Int) -> Level? { all.first { $0.n == n } }

    /// The free games: the first game on each level (1, 5, 12, 18, 23, 26, 31).
    static let freeGames: [Int] = (0..<chapters.count).compactMap { c in all.filter { $0.chapter == c }.map(\.n).min() }
    static func isFree(_ n: Int) -> Bool { freeGames.contains(n) }
    /// the games on screen: all 33, or only the free 7 in the free-only 1.0
    static var shown: [Level] { Release.freeOnly ? all.filter { isFree($0.n) } : all }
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
    private static let oldKey = "nmind.levels.v1"
    private static let key = "nmind.levels.v2"
    private static let streakKey = "nmind.streak.v1"
    @Published private(set) var streak = PlayStreak()
    private static let devKey = "nmind.dev.v1"
    /// Developer mode, for testing: every level open, and a Finish button while you play.
    /// Stars and the streak still count as normal.
    @Published var devMode: Bool {
        didSet { UserDefaults.standard.set(devMode, forKey: LevelStore.devKey) }
    }

    struct Best: Codable { var stars = 0; var seconds = 0.0; var share = 0.0 }
    /// best results by level key
    @Published private(set) var best: [String: Best] = [:]
    /// the level shown on the start screen
    @Published var selected: Int

    private init() {
        if let d = UserDefaults.standard.data(forKey: LevelStore.key),
           let b = try? JSONDecoder().decode([String: Best].self, from: d) {
            best = b
        } else if let d = UserDefaults.standard.data(forKey: LevelStore.oldKey),
                  let old = try? JSONDecoder().decode([Int: Best].self, from: d) {
            // carry stars over from the old numbering, by name
            var moved: [String: Best] = [:]
            for (n, b) in old where n >= 1 && n <= Levels.oldKeys.count { moved[Levels.oldKeys[n - 1]] = b }
            if let e = try? JSONEncoder().encode(moved) { UserDefaults.standard.set(e, forKey: LevelStore.key) }
            best = moved
        }
        if let d = UserDefaults.standard.data(forKey: LevelStore.streakKey),
           let st = try? JSONDecoder().decode(PlayStreak.self, from: d) {
            streak = st
        }
        // Developer mode is for Run in Xcode only; an App Store build ignores a saved one
        #if DEBUG
        devMode = UserDefaults.standard.bool(forKey: LevelStore.devKey)
        #else
        devMode = false
        #endif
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

    private func keyFor(_ n: Int) -> String { Levels.level(n)?.key ?? "n\(n)" }
    func stars(_ n: Int) -> Int { best[keyFor(n)]?.stars ?? 0 }
    var totalStars: Int { Levels.shown.reduce(0) { $0 + stars($1.n) } }
    /// A game is open when its level was bought or Nmind Plus is on, or when it's one of the free
    /// games and the free game before it is finished (the first is always open). Developer mode,
    /// in Run in Xcode only, opens every game. Stars stay when a subscription ends.
    func unlocked(_ n: Int) -> Bool {
        guard let lv = Levels.level(n) else { return false }
        if Release.freeOnly && !Levels.isFree(n) { return false }
        if Build.debug && devMode { return true }
        if Store.shared.owns(lv.chapter) { return true }
        return freeReached(n)
    }

    /// a free game you've reached by playing
    func freeReached(_ n: Int) -> Bool {
        guard let i = Levels.freeGames.firstIndex(of: n) else { return false }
        return i == 0 || stars(Levels.freeGames[i - 1]) > 0 || stars(n) > 0
    }

    /// the free game to finish before `n` opens, if `n` is a free game not reached yet
    func freeBefore(_ n: Int) -> Level? {
        guard let i = Levels.freeGames.firstIndex(of: n), i > 0, !freeReached(n) else { return nil }
        return Levels.level(Levels.freeGames[i - 1])
    }

    /// the first open game not yet finished, or the last open one
    var nextUp: Int {
        Levels.all.first { unlocked($0.n) && stars($0.n) == 0 }?.n
            ?? Levels.all.last { unlocked($0.n) }?.n ?? 1
    }

    /// the next open game after `n`, for the end card
    func following(_ n: Int) -> Level? {
        Levels.all.first { $0.n > n && unlocked($0.n) && stars($0.n) == 0 }
            ?? Levels.all.first { $0.n > n && unlocked($0.n) }
    }

    /// the first level with a game you can't play yet
    var firstLockedChapter: Int? {
        guard !Release.freeOnly else { return nil }
        return Levels.all.first { !unlocked($0.n) }?.chapter
    }

    /// purchases changed: redraw, and keep the selected game one you can play
    func storeChanged() {
        objectWillChange.send()
        if !unlocked(selected) { selected = nextUp }
    }

    /// Saves a finished level. Returns true if it beat the stars you had.
    @discardableResult
    func record(_ n: Int, stars: Int, seconds: Double, share: Double) -> Bool {
        let k = keyFor(n)
        var b = best[k] ?? Best()
        let better = stars > b.stars
        b.stars = max(b.stars, stars)
        b.seconds = b.seconds == 0 ? seconds : min(b.seconds, seconds)
        b.share = max(b.share, share)
        best[k] = b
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
    /// games that work out their own progress (constellation, the climb, call and answer), 0 to 1
    var custom = 0.0
    /// Golden Hour: seconds flown beside the lead balloon
    var followSeconds = 0.0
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
        if level.sceneProgress { return min(1, custom) }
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
        // Soft Gaze: soft, mellow focus fills faster
        let soft = level.game == .soften && mellow && zone >= 1 ? 1.5 : 1.0
        filled += rate * soft * dt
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
        custom = 1
    }

    /// The level's goal is met.
    var goalMet: Bool {
        if level.mode == .heart { return bursts >= level.bursts }
        if level.sceneProgress { return custom >= 1 }
        return filled >= level.fill
    }

    var share: Double { elapsed > 0 ? greenSeconds / elapsed : 0 }

    var stars: Int {
        guard won else { return 0 }
        var s = 1
        if bestRun >= level.hold { s += 1 }
        let met: Bool
        if level.game == .follow { met = elapsed > 0 && followSeconds / elapsed >= level.share }
        else if level.collectibles > 0 { met = collected >= level.collectibles }
        else { met = share >= level.share }
        let third = met && (!level.pops || pops == 0)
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
