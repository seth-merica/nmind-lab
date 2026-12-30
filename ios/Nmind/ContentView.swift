import Combine
import SwiftUI

/// Shown on screen so you can tell which build is on the phone. Kept here, not in the Xcode
/// project file, so updates never touch the file that holds your signing settings.
enum AppInfo {
    static let version = "0.64"
}

enum Palette {
    static let bg = Color(red: 9 / 255, green: 10 / 255, blue: 34 / 255)
    static let teal = Color(red: 47 / 255, green: 227 / 255, blue: 200 / 255)
    static let mist = Color(red: 169 / 255, green: 165 / 255, blue: 210 / 255)
    static let foam = Color(red: 234 / 255, green: 255 / 255, blue: 250 / 255)
    static let current = Color(red: 46 / 255, green: 39 / 255, blue: 116 / 255)
    static let glass = Color(red: 18 / 255, green: 17 / 255, blue: 52 / 255).opacity(0.78)
    static let amber = Color(red: 242 / 255, green: 193 / 255, blue: 78 / 255)
    /// orange is kept for alerts only
    static let alert = Color(red: 226 / 255, green: 96 / 255, blue: 31 / 255)
}

/// Holds the drawing state between frames: the void's shader inputs and the eased look for each mode.
final class DrawState {
    let field = VoidField()
    let play = PlayScene()
    static let renderScale: CGFloat = 0.75
    /// the way of playing on screen now, set each frame
    var mode: PlayMode = .tunnel
    private var last: Date?
    private var alpha = 0.85, sat = 0.8

    // The message band never covers what you look at (the target, or the whole balloon with its
    // focus ring) or a sacred landmark. It sits below the centre by choice, above it when the
    // target is down there, and high up when both are taken; never at the centre or the very top
    // or bottom. It moves as soon as the target comes near, then rests a moment so it doesn't
    // chase the target around.
    static let bandLow = 0.665, bandHigh = 0.33, bandTop = 0.18
    private(set) var bandY = DrawState.bandLow
    private var bandMoved = Date.distantPast
    func band(running: Bool) -> (y: Double, dim: Bool) {
        guard running else { bandY = DrawState.bandLow; bandMoved = .distantPast; return (bandY, false) }
        // in the Grove the text sits above the crown, where nothing grows
        if mode == .tree { bandY = DrawState.bandTop; return (bandY, false) }
        // the balloon's reach already takes in its whole focus ring, so it needs less margin
        let balloon = mode == .balloon
        let ty = play.targetY, near = (balloon ? 0.035 : 0.075) + play.reach
        let zone = play.statueZone
        func sacred(_ y: Double) -> Bool {
            guard let z = zone else { return false }
            return y > Double(z.minY) - 0.05 && y < Double(z.maxY) + 0.05
        }
        func clear(_ y: Double, margin: Double) -> Bool { abs(ty - y) >= near + margin && !sacred(y) }
        let spots = balloon ? [DrawState.bandLow, DrawState.bandHigh, DrawState.bandTop] : [DrawState.bandLow, DrawState.bandHigh]
        let blocked = sacred(bandY)
        if !clear(bandY, margin: 0) && (blocked || Date().timeIntervalSince(bandMoved) > 0.6) {
            // the first clear spot in order of preference; if none is clear, the one farthest from the target
            let pick = spots.first { clear($0, margin: 0.02) }
                ?? spots.filter { !sacred($0) }.max { abs(ty - $0) < abs(ty - $1) } ?? DrawState.bandTop
            if pick != bandY { bandY = pick; bandMoved = Date() }
        } else if bandY != DrawState.bandLow && clear(DrawState.bandLow, margin: 0.06)
                    && Date().timeIntervalSince(bandMoved) > 4 {
            // back to its usual place once that has been clear for a while
            bandY = DrawState.bandLow; bandMoved = Date()
        }
        return (bandY, abs(ty - bandY) < near)
    }

    /// Advances one frame and returns the shader inputs for it.
    func frame(date: Date, engine: Engine, fade: Double, reduce: Bool) -> VoidUniforms {
        let dt = last.map { min(0.1, max(0.001, date.timeIntervalSince($0))) } ?? 1.0 / 60
        last = date
        let live = engine.live
        let running = engine.running

        // each state has its own look; every change is eased over about a second
        let target: (Double, Double)
        if !running { target = (0.85, 0.8) }
        else {
            switch live.mode {
            case .reading: target = (1.0, 1.0)
            case .noFace: target = (0.55, 0.5)
            case .away: target = (0.6, 0.45)
            case .second: target = (0.4, 0.2)
            case .idle: target = (0.85, 0.8)
            }
        }
        let e = min(1, dt * 1.4)
        // the end of a timed session dims the void with the sound
        let dim = running ? 0.25 + 0.75 * fade : 1
        // in Balloon and Heart the void sits further back, behind the scene
        let back: Double
        switch mode {
        // Deep Field leaves the tunnel far behind: open space with only a trace of its colour
        case .tunnel: back = running && play.diving ? 0.22 : 1
        case .balloon: back = running ? 0.6 : 1
        case .heart: back = running ? 0.65 : 1
        case .tree: back = running ? 0.45 : 1
        }
        // the void is brightest at full focus and dims as focus slips, with the ring
        let focusK = running && !engine.calibrating ? 0.55 + 0.45 * play.meterShown : 1
        alpha += (target.0 * dim * back * focusK - alpha) * e
        sat += (target.1 - sat) * e
        return field.update(date: date, live: live, running: running, alpha: alpha, sat: sat, reduce: reduce)
    }

}

struct ContentView: View {
    @StateObject private var engine = Engine()
    @StateObject private var journey = Journey()
    private let ticker = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()
    @State private var drawState = DrawState()
    @State private var showPanel = false
    @State private var toast = ""
    @State private var soundOn = Soundscape.shared.enabled
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.scenePhase) private var phase
    @ObservedObject private var consent = Consent.shared
    @ObservedObject private var shop = Store.shared

    var body: some View {
        ZStack {
            TimelineView(.animation) { tl in
                GeometryReader { geo in
                    let _ = (drawState.mode = journey.run?.level.mode ?? .tunnel)
                    let u = drawState.frame(date: tl.date, engine: engine, fade: journey.fade, reduce: reduce)
                    ZStack {
                        // the kaleidoscope is soft light, so it's drawn at three quarters of the
                        // screen's resolution and scaled up: about half the work per frame, which keeps
                        // the motion smooth while the centre moves
                        let k = DrawState.renderScale
                        let small = CGSize(width: geo.size.width * k, height: geo.size.height * k)
                        Rectangle()
                            .fill(Palette.bg)
                            .frame(width: small.width, height: small.height)
                            .colorEffect(u.shader(size: small))
                            .drawingGroup()
                            .scaleEffect(1 / k, anchor: .topLeading)
                            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                        Canvas { ctx, size in
                            let run = journey.run
                            let pm = run?.level.mode ?? .tunnel
                            drawState.play.drawBack(&ctx, size: size, engine: engine, mode: pm, run: run, field: drawState.field)
                            drawState.play.drawFront(&ctx, size: size, engine: engine, mode: pm, run: run)
                        }
                    }
                }
            }
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .global) { pt in
                guard engine.running && !engine.calibrating else { return }
                let b = UIScreen.main.bounds
                if engine.tap(x: Double(pt.x / max(1, b.width)), y: Double(pt.y / max(1, b.height))) {
                    flash("Tuned to where you tapped")
                } else {
                    flash("Center set where your eyes are now")
                }
            }

            // the 3D layer (Ember's heart, and the balloon in every place) over the 2D scene
            if engine.running && !engine.calibrating, let lv = journey.run?.level, (lv.game == .ember && Scene3D.heartMesh != nil) || lv.mode == .balloon {
                Scene3DView()
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }

            if engine.running && engine.calibrating {
                CalibrationOverlay(engine: engine)
                    .transition(.opacity)
            } else if engine.running {
                RunningOverlay(engine: engine, panel: engine.panel, best: journey.record.deepest, clock: journey.clockText,
                               showPanel: $showPanel, soundOn: $soundOn,
                               devFinish: devFinishAction)
                // every message sits in this band: below the centre target, above the stats
                GeometryReader { g in
                    TimelineView(.periodic(from: .now, by: 0.2)) { _ in
                        let b = drawState.band(running: engine.running)
                        MessageBand(banner: journey.banner, panel: engine.panel, toast: toast)
                            .frame(width: g.size.width - 32)
                            .opacity(b.dim ? 0.45 : 1)
                            .position(x: g.size.width / 2, y: g.size.height * b.y)
                            .animation(.easeInOut(duration: 0.6), value: b.y)
                            .animation(.easeInOut(duration: 0.4), value: b.dim)
                    }
                }
                .allowsHitTesting(false)
            } else if let res = journey.levelResult {
                LevelDoneCard(result: res, next: { lv in
                    withAnimation(.easeInOut(duration: 0.3)) { journey.dismissResult() }
                    journey.play(lv, engine: engine, field: drawState.field)
                }, home: {
                    withAnimation(.easeInOut(duration: 0.3)) { journey.dismissResult() }
                })
                .transition(.opacity)
            } else if let sum = journey.summary {
                SummaryCard(summary: sum, record: journey.record) {
                    withAnimation(.easeInOut(duration: 0.3)) { journey.summary = nil }
                }
                .transition(.opacity)
            } else {
                // the start card scrolls only if it doesn't fit the screen
                ScrollView(showsIndicators: false) {
                    HomeView(engine: engine, journey: journey, field: drawState.field, soundOn: $soundOn)
                        .padding(.vertical, 24)
                }
                .transition(.opacity)
            }

            // the offer for a locked game, never while one is being played
            if let ch = shop.offering, !engine.running {
                StoreSheet(chapter: ch)
                    .transition(.opacity)
            }

            // the consent screen, before the camera reads a face for the first time
            if consent.asking {
                ConsentView()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: consent.asking)
        .animation(.easeInOut(duration: 0.3), value: shop.offering)
        .background(Palette.bg)
        .onChange(of: phase) { _, now in
            // the background, a call, Control Center: everything waits, then carries on
            if now == .active {
                let away = engine.resume()
                Soundscape.shared.resume()
                if away > 2 { journey.welcomeBack() }
            } else {
                engine.suspend()
                Soundscape.shared.suspend()
            }
        }
        .onReceive(ticker) { _ in
            journey.tick(dt: 0.25, engine: engine, field: drawState.field)
        }
        .onChange(of: engine.running) { _, _ in
            // start and stop are handled at once, so the end card shows without a flicker of the start screen
            journey.tick(dt: 0, engine: engine, field: drawState.field)
        }
        .onChange(of: engine.calibrating) { _, now in
            journey.tick(dt: 0, engine: engine, field: drawState.field)
            if !now && engine.running && !engine.calibResult.isEmpty { flash(engine.calibResult, for: 3.5) }
        }
    }

    /// Developer mode's Finish button, while a level is on.
    private var devFinishAction: (() -> Void)? {
        guard Build.debug, LevelStore.shared.devMode, let r = journey.run else { return nil }
        return { r.finishNow() }
    }

    private func flash(_ text: String, for seconds: Double = 1.6) {
        withAnimation(.easeInOut(duration: 0.3)) { toast = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            withAnimation(.easeInOut(duration: 0.4)) { if toast == text { toast = "" } }
        }
    }
}

// MARK: calibration

/// The one-time eye calibration: a dot walks the eyes to the middle and the corners, then asks for
/// wide eyes and a squint. Steady, no flashing.
struct CalibrationOverlay: View {
    @ObservedObject var engine: Engine

    var body: some View {
        let d = engine.calibDot
        GeometryReader { g in
            ZStack {
                Palette.bg.opacity(0.92)

                VStack(spacing: 8) {
                    Text("EYE CALIBRATION · ABOUT 7 SECONDS")
                        .font(.caption2.weight(.semibold)).tracking(1.2)
                        .foregroundStyle(Palette.teal)
                    Text(d.text)
                        .font(.headline).foregroundStyle(Palette.foam)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    if !d.note.isEmpty {
                        Text(d.note)
                            .font(.footnote.weight(.medium)).foregroundStyle(Palette.foam)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text("Once only. It's saved on this phone for good.")
                        .font(.caption).foregroundStyle(Palette.mist)
                }
                .frame(width: g.size.width - 64)
                .position(x: g.size.width / 2, y: g.size.height * 0.62)

                // the dot glides by the clock at the screen's frame rate; its ring shows how far along it is
                TimelineView(.animation) { tl in
                    let el = d.start.map { tl.date.timeIntervalSince($0) } ?? 0
                    let p = CalibPlan.dot(el)
                    let fill = min(1, el / CalibPlan.total)
                    ZStack {
                        Circle().stroke(Palette.foam.opacity(0.18), lineWidth: 2)
                        Circle().trim(from: 0, to: fill)
                            .stroke(Palette.teal, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Circle().fill(Palette.foam).frame(width: 10, height: 10)
                    }
                    .frame(width: 36, height: 36)
                    .position(x: g.size.width * p.x, y: g.size.height * p.y)
                }

                Button(action: { engine.skipCalibration() }) {
                    Text("Skip")
                        .font(.footnote).foregroundStyle(Palette.mist)
                        .padding(.horizontal, 18).padding(.vertical, 8)
                        .background(Capsule().fill(Palette.glass))
                        .overlay(Capsule().stroke(Palette.current, lineWidth: 1))
                }
                .position(x: g.size.width / 2, y: g.size.height - 56)
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: end of a session

struct SummaryCard: View {
    let summary: SessionSummary
    let record: Record
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(summary.completed ? "SESSION COMPLETE" : "SESSION ENDED")
                .font(.caption2.weight(.semibold)).tracking(1.2)
                .foregroundStyle(summary.newBest ? Palette.amber : Palette.teal)
            Text(headline)
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(Palette.foam)
                .fixedSize(horizontal: false, vertical: true)
            Text(line)
                .font(.subheadline).foregroundStyle(Palette.mist)
                .fixedSize(horizontal: false, vertical: true)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                tile(Journey.mmss(summary.seconds), "time")
                tile("\(Int((summary.focus * 100).rounded()))%", "average focus")
                tile(Journey.mmss(summary.mellowSeconds), "in mellow calm")
                tile(Journey.mmss(summary.longestMellow), "calmest stretch")
                tile("World \(summary.world + 1)", VoidWorld.name(summary.world).lowercased())
                tile("\(summary.cleared)", summary.cleared == 1 ? "challenge cleared" : "challenges cleared")
            }
            if summary.dives > 0 {
                Text("\(summary.dives) dive\(summary.dives == 1 ? "" : "s") into the void")
                    .font(.footnote).foregroundStyle(Palette.mist)
            }
            if Build.debug, let a = summary.pulseStart, let b = summary.pulseEnd {
                Text("Pulse hint \(a) → \(b)\(b < a ? ", settling as you went" : "")")
                    .font(.footnote).foregroundStyle(Palette.mist)
            }
            HStack(spacing: 8) {
                small(record.rank, "rank")
                small("\(record.streak) day\(record.streak == 1 ? "" : "s")", "streak")
                small("World \(record.deepest + 1)", "deepest")
            }
            Button(action: done) {
                Text("Done")
                    .font(.headline).foregroundStyle(Palette.bg)
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Palette.teal))
            }
            Text(Build.debug ? "Kept on this iPhone only. Pulse is a visual hint, not a health reading." : "Kept on this iPhone only.")
                .font(.caption).foregroundStyle(Palette.mist.opacity(0.8))
        }
        .padding(22)
        .background(RoundedRectangle(cornerRadius: 22).fill(Palette.glass))
        .overlay(RoundedRectangle(cornerRadius: 22)
            .stroke(summary.newBest ? Palette.amber.opacity(0.6) : Palette.current, lineWidth: 1))
        .padding(.horizontal, 18)
    }

    private var headline: String {
        if summary.newBest { return "Deeper than ever" }
        let share = summary.seconds > 0 ? summary.mellowSeconds / summary.seconds : 0
        if share > 0.4 { return "A soft, deep dive" }
        if summary.focus > 0.6 { return "Steady and focused" }
        return "Time well spent"
    }

    private var line: String {
        let world = "World \(summary.world + 1) · \(VoidWorld.name(summary.world))"
        if summary.newBest { return "You reached \(world), your deepest yet." }
        return "You reached \(world)."
    }

    private func tile(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(.title3, design: .monospaced).weight(.semibold))
                .foregroundStyle(Palette.foam).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption2).foregroundStyle(Palette.mist).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Palette.current.opacity(0.35)))
    }

    private func small(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.caption.weight(.semibold)).foregroundStyle(Palette.foam)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption2).foregroundStyle(Palette.mist)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10).fill(Palette.current.opacity(0.35)))
    }
}

// MARK: while running

struct RunningOverlay: View {
    @ObservedObject var engine: Engine
    let panel: Panel
    let best: Int
    let clock: String
    @Binding var showPanel: Bool
    @Binding var soundOn: Bool
    /// developer mode: finish the level now
    var devFinish: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 10) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Nmind").font(.headline).foregroundStyle(Palette.foam)
                    Text(Build.debug ? "v\(AppInfo.version)\(clock.isEmpty ? "" : " · " + clock)" : clock)
                        .font(.system(.caption2, design: .monospaced)).foregroundStyle(Palette.mist)
                }
                Spacer()
                Button(action: {
                    soundOn.toggle()
                    Soundscape.shared.setEnabled(soundOn)
                }) {
                    Image(systemName: soundOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .font(.footnote).foregroundStyle(soundOn ? Palette.teal : Palette.mist)
                        .frame(width: 34, height: 30)
                        .background(Capsule().fill(Palette.glass))
                        .overlay(Capsule().stroke(Palette.current, lineWidth: 1))
                }
                .accessibilityLabel(soundOn ? "Sound on" : "Sound off")
                if let f = devFinish { pill("Finish", f) }
                #if DEBUG
                pill(showPanel ? "Hide view" : "Camera view") { showPanel.toggle() }
                #endif
                pill("Stop") { engine.stop() }
            }
            .padding(.horizontal, 16)

            if Build.debug && showPanel {
                SignalPanel(panel: panel)
                    .padding(.horizontal, 12)
                    .transition(.opacity)
            }

            Spacer(minLength: 0)

            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    stat("\(Int((panel.F * 100).rounded()))%", "focus")
                    stat(calmShort, "calm")
                    stat("\(panel.depth + 1) · \(VoidWorld.name(panel.depth).components(separatedBy: " ").first ?? "")", "depth · best \(max(best, panel.depth) + 1)")
                    #if DEBUG
                    stat(panel.heart.map { panel.heartDrop >= 2 ? "\($0) ↓\(panel.heartDrop)" : "\($0)" } ?? "—", "heart")
                    #endif
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Palette.current.opacity(0.6))
                        Capsule().fill(Palette.teal).frame(width: g.size.width * max(0.01, panel.F))
                            .animation(.easeInOut(duration: 0.4), value: panel.F)
                    }
                }
                .frame(height: 4)
            }
            .padding(.horizontal, 16)
            // lifted off the very bottom edge so the numbers stay in view
            .padding(.bottom, 84)
        }
        .padding(.top, 8)
    }

    private var calmShort: String {
        if panel.mode != .reading { return "Paused" }
        switch panel.verdict {
        case .mellow: return "Mellow"
        case .tense: return "Tense"
        case .learning: return "Learning"
        default: return panel.verdict.rawValue
        }
    }

    private func pill(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.footnote.weight(.medium)).foregroundStyle(Palette.foam)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .glassCard(15)
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.system(.subheadline, design: .monospaced).weight(.semibold))
                .foregroundStyle(Palette.foam).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption2).foregroundStyle(Palette.mist)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .glassCard(12)
    }
}

// MARK: the message band

extension Panel {
    var caption: (String, String) {
        switch mode {
        case .noFace, .idle: return ("Looking for you", "Bring your face back into view. Your place is held for a moment.")
        case .away: return ("Paused", "Look back at the center to continue.")
        case .second: return ("Paused", "Someone else is in view. Nmind pauses until it's just you.")
        case .reading: break
        }
        switch verdict {
        case .learning: return ("Learning your resting face · \(learnLeft)s", "Breathe normally and rest your eyes on the center.")
        case .restless: return ("Settle", "Let your eyes rest on the center. Keep your head still.")
        case .settling: return ("Settling", "Good. Breathe out slowly and let your eyes go soft.")
        case .tense: return ("Steady, but held", "You are holding it with effort. Soften your eyes, unclench your jaw, let your brow go.")
        case .mellow: return ("Mellow calm", "Easy and soft. Let it carry you deeper.")
        case .paused: return ("Paused", "Look back at the center to continue.")
        }
    }

}

/// See-through frosted glass: the void shows through, softly blurred, with a fine light edge.
struct GlassCard: ViewModifier {
    let radius: CGFloat
    var edge: Color? = nil
    func body(content: Content) -> some View {
        content
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: radius).fill(.ultraThinMaterial).opacity(0.85)
                    RoundedRectangle(cornerRadius: radius)
                        .fill(LinearGradient(colors: [Color.white.opacity(0.10), Color.white.opacity(0.02)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing))
                }
                .environment(\.colorScheme, .dark))
            .overlay(RoundedRectangle(cornerRadius: radius)
                .stroke(edge.map { AnyShapeStyle($0) } ?? AnyShapeStyle(LinearGradient(colors: [Color.white.opacity(0.35), Color.white.opacity(0.06)],
                                                                                        startPoint: .topLeading, endPoint: .bottomTrailing)),
                        lineWidth: 1))
    }
}

extension View {
    func glassCard(_ radius: CGFloat, edge: Color? = nil) -> some View { modifier(GlassCard(radius: radius, edge: edge)) }
}

/// One message at a time, in the band below the centre target: a reward or challenge first,
/// then a quick notice, otherwise the coaching line.
struct MessageBand: View {
    let banner: Banner?
    let panel: Panel
    let toast: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let b = banner {
                HStack(alignment: .firstTextBaseline) {
                    Text(b.title).font(.headline)
                        .foregroundStyle(b.tone == .reward ? Palette.amber : b.tone == .challenge ? Palette.teal : Palette.foam)
                    Spacer()
                    if let s = b.secondsLeft {
                        Text("\(s)s").font(.system(.footnote, design: .monospaced)).foregroundStyle(Palette.mist)
                    }
                }
                Text(b.detail).font(.footnote).foregroundStyle(Palette.mist)
                    .fixedSize(horizontal: false, vertical: true)
                if let p = b.progress {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Palette.current.opacity(0.6))
                            Capsule().fill(Palette.teal).frame(width: max(4, g.size.width * p))
                                .animation(.easeInOut(duration: 0.3), value: p)
                        }
                    }
                    .frame(height: 4)
                }
            } else if !toast.isEmpty {
                Text(toast).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.foam)
            } else {
                let c = panel.caption
                Text(c.0).font(.subheadline.weight(.semibold))
                    .foregroundStyle(panel.verdict == .tense && panel.mode == .reading ? Palette.amber : Palette.teal)
                Text(c.1).font(.footnote).foregroundStyle(Palette.mist)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .glassCard(16, edge: banner?.tone == .reward ? Palette.amber.opacity(0.6) : nil)
        .animation(.easeInOut(duration: 0.35), value: banner)
    }
}

// MARK: Camera view readout

struct SignalPanel: View {
    let panel: Panel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(panel.verdict.rawValue + (panel.verdict == .learning ? " · \(panel.learnLeft)s" : ""))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(panel.verdict == .tense ? Palette.amber : Palette.teal)
                Text(String(format: "tense %.2f · mellow %.2f · still %.2f · center %.0f%% · %.0f fps",
                            panel.tension, panel.mellow, panel.still, panel.lock * 100, panel.fps))
                    .font(.system(size: 10, design: .monospaced)).foregroundStyle(Palette.mist)
                Text(panel.steer)
                    .font(.system(size: 10, design: .monospaced)).foregroundStyle(Palette.mist)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).stroke(Palette.current, lineWidth: 1))

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(CalmReader.signalOrder, id: \.0) { item in
                        let s = panel.signals[item.0] ?? Signal()
                        HStack {
                            Text(item.1).foregroundStyle(Palette.mist)
                            Spacer()
                            Text(s.text)
                                .foregroundStyle(s.conf >= 0.25 ? (s.lean > 0 ? Palette.amber : s.lean < -1 ? Palette.teal : Palette.foam) : Palette.foam.opacity(0.6))
                            HStack(spacing: 2) {
                                ForEach(0..<4, id: \.self) { i in
                                    Circle()
                                        .fill(s.conf > (Double(i) + 0.5) / 4 ? Palette.mist : Palette.mist.opacity(0.22))
                                        .frame(width: 5, height: 5)
                                }
                            }
                            .frame(width: 30, alignment: .trailing)
                        }
                        .font(.system(size: 11, design: .monospaced))
                        .padding(.vertical, 4)
                        Divider().overlay(Palette.current.opacity(0.6))
                    }
                }
            }
            .frame(maxHeight: 300)

            Text("Pupil size: iOS does not give apps the raw infrared image, so it can't be read here either.")
                .font(.system(size: 10)).foregroundStyle(Palette.mist.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 14).fill(Palette.glass))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Palette.current, lineWidth: 1))
    }
}
