import SwiftUI

// The start screen: the level you're on, the map of every level, and free flow.

struct HomeView: View {
    @ObservedObject var engine: Engine
    @ObservedObject var journey: Journey
    let field: VoidField
    @Binding var soundOn: Bool
    @ObservedObject private var store = LevelStore.shared
    @ObservedObject private var shop = Store.shared
    /// a line under the map after tapping a free game you haven't reached yet
    @State private var mapNote = ""

    private var selected: Level { Levels.level(store.selected) ?? Levels.all[0] }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(Build.debug ? "NMIND v\(AppInfo.version) · FACE ID CAMERA" : "NMIND")
                    .font(.caption2.weight(.semibold)).tracking(1.2)
                    .foregroundStyle(Palette.teal)
                Text("Calm focus, one game at a time")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(Palette.foam)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Rest your eyes on the center. When focus and calm are both high, the ring glows green and fills. Fill it to finish the game.")
                    .font(.subheadline).foregroundStyle(Palette.mist)
                    .fixedSize(horizontal: false, vertical: true)
            }

            streakRow

            levelCard

            if selected.mode == .tree { TreeShaper(species: selected.game.treeSpecies).id(selected.key) }

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("LEVELS").font(.caption2.weight(.semibold)).tracking(1.2).foregroundStyle(Palette.mist)
                    Spacer()
                    Label("\(store.totalStars) of \(Levels.shown.count * 3)", systemImage: "star.fill")
                        .font(.caption.weight(.semibold)).foregroundStyle(Palette.amber)
                }
                ForEach(0..<Levels.chapters.count, id: \.self) { ch in
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(ch + 1) · \(Levels.chapters[ch])")
                            .font(.footnote.weight(.semibold)).foregroundStyle(Palette.foam)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 10) {
                            ForEach(Levels.shown.filter { $0.chapter == ch }) { lv in
                                LevelDot(level: lv, stars: store.stars(lv.n), unlocked: store.unlocked(lv.n),
                                         selected: store.selected == lv.n) {
                                    tapGame(lv)
                                }
                            }
                        }
                    }
                }
            }

            if !mapNote.isEmpty {
                Text(mapNote).font(.footnote).foregroundStyle(Palette.mist)
                    .fixedSize(horizontal: false, vertical: true)
            }

            PurchasesRow()

            freeFlow

            #if DEBUG
            VStack(alignment: .leading, spacing: 4) {
                Toggle(isOn: $store.devMode) {
                    Text("Developer mode").font(.footnote.weight(.semibold)).foregroundStyle(Palette.foam)
                }
                .tint(Palette.amber)
                Text(store.devMode ? "Every game is open, and a Finish button ends a game as won. Stars and the streak still count."
                                   : "For testing: opens every game.")
                    .font(.caption).foregroundStyle(Palette.mist)
                    .fixedSize(horizontal: false, vertical: true)
            }
            #endif
            Button(action: { Consent.shared.whenAgreed { engine.start(calibrate: true) } }) {
                Text(Engine.isCalibrated ? "Recalibrate eyes" : "Your first game starts with about seven seconds of eye calibration, once")
                    .font(.footnote)
                    .foregroundStyle(Engine.isCalibrated ? Palette.teal : Palette.mist)
                    .frame(maxWidth: .infinity)
            }
            .disabled(!Engine.isCalibrated)
            if !engine.message.isEmpty {
                Text(engine.message).font(.footnote).foregroundStyle(Palette.alert)
                    .fixedSize(horizontal: false, vertical: true)
                if engine.cameraOff {
                    Button(action: openAppSettings) {
                        Text("Open Settings")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.foam)
                            .frame(maxWidth: .infinity).padding(.vertical, 11)
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Palette.teal, lineWidth: 1))
                    }
                }
            }
            Text("Everything runs on this iPhone. The camera follows your eyes and face while you play; camera images are never saved or sent. Your eye calibration and progress stay on this phone.")
                .font(.caption).foregroundStyle(Palette.mist.opacity(0.8))
                .fixedSize(horizontal: false, vertical: true)
            AppLinksRow()
        }
        .padding(22)
        .background(RoundedRectangle(cornerRadius: 22).fill(Palette.glass))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Palette.current, lineWidth: 1))
        .padding(.horizontal, 18)
    }

    /// A tap on the map: an open game is selected; a free game not reached yet says which to finish
    /// first; any other locked game offers its level and Nmind Plus.
    private func tapGame(_ lv: Level) {
        mapNote = ""
        if store.unlocked(lv.n) {
            store.selected = lv.n
        } else if let before = store.freeBefore(lv.n) {
            mapNote = "Game \(lv.n) is free. Finish game \(before.n), \(before.name), to open it."
        } else {
            shop.offer(lv.chapter)
        }
    }

    /// The play streak: days in a row with a game played.
    private var streakRow: some View {
        let st = store.streak
        let cur = st.current
        let played = st.playedTodayCount
        let line: String
        if played > 0 {
            line = played == 1 ? "1 game played today. You're set for today." : "\(played) games played today. You're set for today."
        } else if cur > 0 {
            line = "Play a game today to keep it going."
        } else {
            line = "Play a game a day. Finish it, or stay with it for a minute."
        }
        return HStack(spacing: 12) {
            Image(systemName: "flame.fill")
                .font(.title2)
                .foregroundStyle(cur > 0 ? Palette.amber : Palette.mist.opacity(0.45))
            VStack(alignment: .leading, spacing: 2) {
                Text(cur == 0 ? "Start a streak" : (cur == 1 ? "1 day streak" : "\(cur) day streak"))
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.foam)
                Text(line).font(.caption).foregroundStyle(Palette.mist)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 2) {
                if st.best > 1 { Text("Best \(st.best)").font(.caption.weight(.semibold)).foregroundStyle(Palette.foam) }
                if st.rests > 0 {
                    Text(st.rests == 1 ? "1 rest day saved" : "\(st.rests) rest days saved")
                        .font(.caption2).foregroundStyle(Palette.mist)
                }
                if st.totalPlayed > 0 { Text("\(st.totalPlayed) played").font(.caption2).foregroundStyle(Palette.mist) }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(Palette.current.opacity(0.35)))
        .accessibilityElement(children: .combine)
    }

    /// The selected level, ready to play.
    private var levelCard: some View {
        let lv = selected
        let st = store.stars(lv.n)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("GAME \(lv.n) · \(Levels.chapters[lv.chapter].uppercased())\(Levels.isFree(lv.n) && !shop.owns(lv.chapter) && !Release.freeOnly ? " · FREE" : "")")
                    .font(.caption2.weight(.semibold)).tracking(1.2).foregroundStyle(Palette.teal)
                Spacer()
                StarRow(stars: st, size: 13)
            }
            HStack(spacing: 10) {
                Image(systemName: lv.mode.icon).font(.title3).foregroundStyle(Palette.teal)
                Text(lv.name).font(.system(size: 24, weight: .semibold)).foregroundStyle(Palette.foam)
            }
            Text(lv.intro).font(.subheadline).foregroundStyle(Palette.mist)
                .fixedSize(horizontal: false, vertical: true)
            Text("\(lv.goal) · about \(minutes(lv.minutes)) · ★★★ for \(lv.threeStar)")
                .font(.caption).foregroundStyle(Palette.mist)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: { Consent.shared.whenAgreed { journey.play(lv, engine: engine, field: field) } }) {
                Text(st > 0 ? "Play game \(lv.n) again" : "Play game \(lv.n)")
                    .font(.headline).foregroundStyle(Palette.bg)
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Palette.teal))
            }
            .disabled(!store.unlocked(lv.n))
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18).fill(Palette.current.opacity(0.35)))
    }

    private var freeFlow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("FREE FLOW").font(.caption2.weight(.semibold)).tracking(1.2).foregroundStyle(Palette.mist)
            Text("The tunnel with no goal: as long as you like, with calm challenges along the way.")
                .font(.footnote).foregroundStyle(Palette.mist)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                ForEach(Journey.lengths, id: \.self) { m in
                    let on = journey.plannedMinutes == m
                    Button(action: { journey.plannedMinutes = m }) {
                        Text(m == 0 ? "Open" : "\(m) min")
                            .font(.footnote.weight(on ? .semibold : .regular))
                            .foregroundStyle(on ? Palette.bg : Palette.foam)
                            .lineLimit(1).minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity).padding(.vertical, 8)
                            .background(Capsule().fill(on ? Palette.teal : Palette.current.opacity(0.45)))
                    }
                }
                Button(action: {
                    soundOn.toggle()
                    Soundscape.shared.setEnabled(soundOn)
                }) {
                    Image(systemName: soundOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .font(.footnote)
                        .foregroundStyle(soundOn ? Palette.teal : Palette.mist)
                        .frame(width: 38).padding(.vertical, 8)
                        .background(Capsule().fill(Palette.current.opacity(0.45)))
                }
                .accessibilityLabel(soundOn ? "Sound on" : "Sound off")
            }
            Button(action: { Consent.shared.whenAgreed { journey.playFree(engine: engine, field: field) } }) {
                Text("Start free flow")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Palette.foam)
                    .frame(maxWidth: .infinity).padding(.vertical, 11)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Palette.teal, lineWidth: 1))
            }
            if journey.record.sessions > 0 {
                Text("Deepest world \(journey.record.deepest + 1) · \(journey.record.streak) day streak · \(journey.record.rank)")
                    .font(.caption2).foregroundStyle(Palette.mist)
            }
        }
    }

    private func minutes(_ m: Double) -> String {
        if m < 1.01 { return "1 minute" }
        let s = Int((m * 60).rounded())
        return s % 60 == 0 ? "\(s / 60) minutes" : String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct StarRow: View {
    let stars: Int
    var size: CGFloat = 12
    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { i in
                Image(systemName: i < stars ? "star.fill" : "star")
                    .font(.system(size: size, weight: .semibold))
                    .foregroundStyle(i < stars ? Palette.amber : Palette.mist.opacity(0.35))
            }
        }
    }
}

/// One level on the map.
struct LevelDot: View {
    let level: Level
    let stars: Int
    let unlocked: Bool
    let selected: Bool
    let tap: () -> Void

    var body: some View {
        Button(action: tap) {
            VStack(spacing: 4) {
                ZStack {
                    Circle().fill(unlocked ? Palette.current.opacity(stars > 0 ? 0.75 : 0.45) : Palette.current.opacity(0.2))
                    Circle().stroke(selected ? Palette.teal : Palette.current, lineWidth: selected ? 2 : 1)
                    if unlocked {
                        VStack(spacing: 0) {
                            Text("\(level.n)").font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.foam)
                            Image(systemName: level.mode.icon).font(.system(size: 8)).foregroundStyle(Palette.teal.opacity(0.9))
                        }
                    } else {
                        Image(systemName: "lock.fill").font(.system(size: 12)).foregroundStyle(Palette.mist.opacity(0.5))
                    }
                }
                .frame(width: 46, height: 46)
                StarRow(stars: stars, size: 7)
                    .opacity(unlocked ? 1 : 0.3)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Game \(level.n), \(level.name), \(stars) stars\(unlocked ? "" : ", locked")")
    }
}

/// The card at the end of a level.
struct LevelDoneCard: View {
    let result: LevelResult
    let next: (Level) -> Void
    let home: () -> Void
    @State private var shown = 0

    private var lv: Level { result.level }
    private var following: Level? { LevelStore.shared.following(lv.n) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(result.won ? "GAME \(lv.n) COMPLETE" : "GAME \(lv.n) PAUSED")
                .font(.caption2.weight(.semibold)).tracking(1.2)
                .foregroundStyle(result.won ? Palette.amber : Palette.teal)
            Text(lv.name).font(.system(size: 28, weight: .medium)).foregroundStyle(Palette.foam)
            if result.won {
                HStack(spacing: 10) {
                    ForEach(0..<3, id: \.self) { i in
                        Image(systemName: i < shown ? "star.fill" : "star")
                            .font(.system(size: 34, weight: .semibold))
                            .foregroundStyle(i < shown ? Palette.amber : Palette.mist.opacity(0.3))
                            .scaleEffect(i < shown ? 1 : 0.85)
                    }
                }
                .frame(maxWidth: .infinity)
                .onAppear {
                    for i in 0..<result.stars {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35 + 0.45 * Double(i)) {
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) { shown = i + 1 }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    check(true, "Finish the game")
                    check(result.bestRun >= lv.hold, "Stay green for \(Journey.mmss(lv.hold)) in a row (best \(Journey.mmss(result.bestRun)))")
                    if lv.collectibles > 0 {
                        check(result.collected >= lv.collectibles && (!lv.pops || result.pops == 0),
                              "Gather \(lv.threeStar) (\(result.collected) of \(lv.collectibles)\(lv.pops ? ", \(result.pops) popped" : ""))")
                    } else {
                        check(result.share >= lv.share, "\(lv.threeStar) (you had \(Int((result.share * 100).rounded()))%)")
                    }
                }
                Text("\(Journey.mmss(result.seconds)) · \(Int((result.share * 100).rounded()))% in the green\(result.returns > 0 ? " · \(result.returns) returns" : "")\(result.improved ? " · new best" : "")")
                    .font(.footnote).foregroundStyle(Palette.mist)
            } else {
                Text("You filled \(Int((result.progress * 100).rounded()))% of it. Nothing is lost by stopping; start again whenever you like.")
                    .font(.subheadline).foregroundStyle(Palette.mist)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let n = result.streak {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "flame.fill").font(.title3).foregroundStyle(Palette.amber)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(streakTitle(n)).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.foam)
                        Text(streakLine(n)).font(.caption).foregroundStyle(Palette.mist)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            if result.won, let nx = following {
                VStack(alignment: .leading, spacing: 4) {
                    Text("NEXT · GAME \(nx.n)").font(.caption2.weight(.semibold)).tracking(1.2).foregroundStyle(Palette.teal)
                    HStack(spacing: 8) {
                        Image(systemName: nx.mode.icon).foregroundStyle(Palette.teal)
                        Text(nx.name).font(.headline).foregroundStyle(Palette.foam)
                    }
                    Text(nx.intro).font(.footnote).foregroundStyle(Palette.mist)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14).fill(Palette.current.opacity(0.35)))
                primary("Play game \(nx.n)") { next(nx) }
                HStack(spacing: 8) {
                    secondary("Replay") { next(lv) }
                    secondary("Home", home)
                }
            } else if result.won, let ch = LevelStore.shared.firstLockedChapter {
                Text("That was the last free game you've reached. Open more with a level of your own or Nmind Plus. Free flow is always open.")
                    .font(.footnote).foregroundStyle(Palette.mist)
                    .fixedSize(horizontal: false, vertical: true)
                primary("See more games") { Store.shared.offer(ch) }
                secondary("Home", home)
            } else if result.won {
                Text("That was the last game. Free flow is always open.")
                    .font(.footnote).foregroundStyle(Palette.mist)
                primary("Home", home)
            } else {
                primary("Try again") { next(lv) }
                secondary("Home", home)
            }
        }
        .padding(22)
        .background(RoundedRectangle(cornerRadius: 22).fill(Palette.glass))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(result.won ? Palette.amber.opacity(0.6) : Palette.current, lineWidth: 1))
        .padding(.horizontal, 18)
    }

    private func streakTitle(_ n: StreakNews) -> String {
        if n.extended {
            if n.days == 1 { return "Streak started: day 1" }
            return "\(n.days) day streak" + (n.best ? ", your longest yet" : "")
        }
        return "\(n.days) day streak · \(n.today) games today"
    }

    private func streakLine(_ n: StreakNews) -> String {
        if n.earnedRest { return "7 days in a row earns a rest day, so one missed day won't break your streak." }
        if n.usedRest { return "A saved rest day covered the day you missed." }
        if n.extended { return "Play a game tomorrow to keep it going." }
        return "Today already counts. Every game adds to your total."
    }

    private func check(_ ok: Bool, _ s: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: ok ? "star.fill" : "star")
                .font(.caption).foregroundStyle(ok ? Palette.amber : Palette.mist.opacity(0.5))
                .padding(.top, 2)
            Text(s).font(.footnote).foregroundStyle(ok ? Palette.foam : Palette.mist)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func primary(_ s: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(s).font(.headline).foregroundStyle(Palette.bg)
                .frame(maxWidth: .infinity).padding(.vertical, 14)
                .background(RoundedRectangle(cornerRadius: 14).fill(Palette.teal))
        }
    }

    private func secondary(_ s: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(s).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.foam)
                .frame(maxWidth: .infinity).padding(.vertical, 11)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Palette.teal, lineWidth: 1))
        }
    }
}
